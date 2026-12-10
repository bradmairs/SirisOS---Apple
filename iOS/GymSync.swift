import Foundation
import HealthKit
import SirisKit

/// One SirisGym workout on the iPhone and the Watch (0.5.0, SirisOS 12.26).
///
/// SirisOS keeps the workout in progress. The web app in this app reads and writes it there, and this passes the
/// Watch's side through: a workout started on the Watch becomes the one in progress, a set ticked on the Watch is
/// ticked there, and anything changed on the phone (or the PC) is sent to the Watch. Finishing or discarding on
/// either ends both. The Watch still never talks to SirisOS itself.
@MainActor
final class GymSync {
    private let api: APIClient
    private let watch: PhoneConnector
    private unowned let model: AppModel
    private let defaults = UserDefaults.standard

    /// SirisOS's copy, as last read. 0.11.0: and on the Lock Screen.
    private(set) var doc: ActiveWorkout? {
        didSet { GymLiveActivity.shared.show(doc, unit: model.gymUnit) }
    }
    /// How many of the Watch's own changes have been passed on, by workout. See `Workout.edits`.
    private var watchEdits: [String: Int] = [:]
    private var sentToWatch: (workout: Workout, at: Date)?
    private var askedWatchToStart: (id: String, at: Date)?
    private var lastVitals = Date.distantPast
    private var tail: Task<Void, Never>?
    private var loop: Task<Void, Never>?

    /// A workout older than this is one that was left open, not one in progress: it isn't started on the Watch.
    static let fresh: TimeInterval = 6 * 3600

    init(api: APIClient, watch: PhoneConnector, model: AppModel) {
        self.api = api
        self.watch = watch
        self.model = model
    }

    /// One thing at a time, in the order they happened.
    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let before = tail
        tail = Task { @MainActor in
            await before?.value
            await work()
        }
    }

    // MARK: While the app's open

    /// Look at SirisOS every few seconds: 3 with a workout going, 15 without.
    func start() {
        guard loop == nil else { return }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.lookSoon()
                let busy = self.doc?.session != nil || self.model.live.isLive
                try? await Task.sleep(nanoseconds: busy ? 3_000_000_000 : 15_000_000_000)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    /// The web app changed the workout (or something else did): look now.
    func lookSoon() { enqueue { [weak self] in await self?.look() } }

    // MARK: From the Watch

    func received(_ message: [String: Any]) {
        if message[WatchMessage.liveKey] != nil, let workout = model.live.workout {
            enqueue { [weak self] in await self?.watchChanged(workout) }
        }
        if let id = message[WatchMessage.liveEndedKey] as? String {
            let how = ActiveEnd(rawValue: message[WatchMessage.howKey] as? String ?? "") ?? .finished
            let empty = (model.live.ended?.setsLogged ?? 0) == 0
            enqueue { [weak self] in await self?.watchEnded(id, how: how, empty: empty) }
        }
        if message[WatchMessage.heartRateKey] != nil || message[WatchMessage.energyKey] != nil { sendVitals() }
    }

    private func watchChanged(_ workout: Workout) async {
        let edits = workout.edits ?? 0
        let known = watchEdits[workout.id]
        let changed = known.map { edits > $0 } ?? false
        guard changed || known == nil else { return }  // the Watch repeating itself, or showing what it was sent
        for _ in 0..<2 {
            guard let doc = try? await api.activeWorkout() else { return }  // no signal: it goes with the next change
            self.doc = doc
            guard let session = doc.session, let id = doc.id else {
                if let ended = doc.ended, ended.id == workout.id {  // over on the phone while the Watch was out of reach
                    watch.send(WatchMessage.end(workout.id, how: ActiveEnd(rawValue: ended.how ?? "") ?? .finished))
                    watchEdits[workout.id] = edits
                    return
                }
                if await begin(workout, base: doc.rev) { watchEdits[workout.id] = edits; return }
                continue
            }
            if id != workout.id {
                // Something else is in progress on SirisOS. One still going wins, and the Watch takes it. One left
                // open from another day gives way to the workout just started on the Watch.
                if isFresh(session), workout.setsLogged == 0 {
                    watchEdits[workout.id] = edits
                    await look()
                    return
                }
                if await begin(workout, base: doc.rev) { watchEdits[workout.id] = edits; return }
                continue
            }
            let next = ActiveBridge.apply(workout.entries, to: session, untick: changed)
            let rest = changed ? ActiveBridge.rest(from: workout, now: Date()) : doc.rest
            if next == session, !changed || (rest == nil && doc.rest == nil) {
                watchEdits[workout.id] = edits
                return
            }
            do {
                self.doc = try await api.putActiveWorkout(session: next, rest: rest, base: doc.rev)
                watchEdits[workout.id] = edits
                nudgeWeb()
                return
            } catch APIError.server(409, _) {
                continue  // the phone changed it at the same moment: read it again and tick onto that
            } catch {
                return
            }
        }
    }

    /// A workout started on the Watch becomes the one in progress, as the web app would have started it.
    private func begin(_ workout: Workout, base: Int) async -> Bool {
        var plan: JSONValue?
        if let p = workout.plan, !p.routine.isEmpty { plan = try? await api.gymPlanJSON(routine: p.routine, day: p.day) }
        let session = ActiveBridge.session(from: workout, plan: plan)
        guard let doc = try? await api.putActiveWorkout(session: session, plan: plan, rest: ActiveBridge.rest(from: workout, now: Date()), base: base) else { return false }
        self.doc = doc
        model.web.open(path: "/gym/workout")  // behind the live screen: close it and the usual workout is there
        return true
    }

    private func watchEnded(_ id: String, how: ActiveEnd, empty: Bool) async {
        remember(ended: id, how: how == .finished && empty ? .discarded : how)
        if how == .discarded || empty {
            // Finished with nothing ticked is a discard: there's no workout to save.
            if (try? await api.endActiveWorkout(id: id, how: .discarded)) != nil { nudgeWeb() }
            doc = nil
        }
        // Finished: the workout itself follows (queued, so it arrives even if this didn't), and `save` ends it.
    }

    /// The finished workout from the Watch. Saved as the web app's richer copy (warm-ups, notes, anything logged
    /// on the phone) with the Watch's sets ticked. False if that couldn't be done: it goes to the outbox as it is.
    func save(_ finished: GymSession) async -> Bool {
        remember(ended: finished.id, how: .finished)
        guard let doc = try? await api.activeWorkout(), doc.id == finished.id, let session = doc.session else { return false }
        let merged = ActiveBridge.finished(ActiveBridge.apply(finished.entries, to: session, untick: false),
                                           endedAt: finished.ended_at ?? GymTime.stamp(Date()))
        guard (try? await api.saveGymSession(json: merged)) != nil else { return false }
        _ = try? await api.endActiveWorkout(id: finished.id, how: .finished)
        model.live.end(finished.id, how: ActiveEnd.finished.rawValue)  // 0.12.7: saved, so it's over here too
        self.doc = nil
        nudgeWeb()
        return true
    }

    // MARK: From SirisOS

    private func look() async {
        guard await api.isPaired, let doc = try? await api.activeWorkout() else { return }
        self.doc = doc
        guard let session = doc.session, let id = doc.id, !doc.isEditing else {
            // Nothing in progress. If the Watch is still on the one that just ended, end it there too.
            if let live = model.live.workout, let ended = doc.ended, ended.id == live.id {
                watch.send(WatchMessage.end(live.id, how: ActiveEnd(rawValue: ended.how ?? "") ?? .finished))
                // 0.12.7: and off the phone's screen, without waiting for the Watch to say so (it may not be in reach).
                model.live.end(live.id, how: ended.how ?? ActiveEnd.finished.rawValue)
            } else if let live = model.live.workout, model.live.isQuiet(now: Date()), !WorkoutMirror.shared.isMirroring {
                // Nothing on SirisOS, nothing heard from the Watch for a while and no Health workout mirrored: it's over.
                model.live.end(live.id, how: live.setsLogged > 0 ? ActiveEnd.finished.rawValue : ActiveEnd.discarded.rawValue)
            }
            sentToWatch = nil
            return
        }
        if let ended = endedOnWatch(id) {
            // The Watch is done with this one but SirisOS wasn't told (no signal then). A finished one waits a
            // minute for the workout itself to arrive, so the richer copy is the one saved.
            if ended.how == .discarded || Date().timeIntervalSince(ended.at) > 60 {
                if (try? await api.endActiveWorkout(id: id, how: ended.how)) != nil { nudgeWeb() }
            }
            return
        }
        guard let remote = ActiveBridge.workout(from: doc) else { return }
        if let live = model.live.workout, live.id == id {
            // Both are on it. Send the Watch what it doesn't have, unless it has a change of its own on the way.
            guard (live.edits ?? 0) == (watchEdits[id] ?? 0), !ActiveBridge.same(live, remote) else { return }
            if let sent = sentToWatch, ActiveBridge.same(sent.workout, remote), Date().timeIntervalSince(sent.at) < 6 { return }
            sentToWatch = (remote, Date())
            watch.send(WatchMessage.remote(remote))
        } else if isFresh(session) {
            // Started on the phone (or the PC): start it on the Watch, as a strength workout, and keep asking
            // until the Watch says it's on it.
            if askedWatchToStart?.id != id || Date().timeIntervalSince(askedWatchToStart?.at ?? .distantPast) > 20 {
                askedWatchToStart = (id, Date())
                startWatchApp()
            }
            watch.send(WatchMessage.remote(remote), queueIfUnreachable: false)
        }
    }

    private func isFresh(_ session: JSONValue) -> Bool {
        guard let started = session["started_at"]?.string.flatMap(GymTime.date) else { return false }
        return Date().timeIntervalSince(started) < Self.fresh
    }

    /// Open SirisGym on the Watch into a workout, the way Apple's own apps do from the iPhone.
    private func startWatchApp() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        HKHealthStore().startWatchApp(with: configuration) { _, _ in }
    }

    // MARK: Heart rate and calories, to the workout pages

    private func sendVitals() {
        guard let id = model.live.workout?.id else { return }
        let hr = model.live.heartRate > 0 ? model.live.heartRate : nil
        let kcal = model.live.energy > 0 ? model.live.energy : nil
        // Straight into this app's page, so the pill moves with the Watch…
        model.web.run("window.dispatchEvent(new CustomEvent('sirisos:app-vitals',{detail:{hr:\(hr.map { String(Int($0.rounded())) } ?? "null"),kcal:\(kcal.map { String(Int($0.rounded())) } ?? "null")}}))")
        // …and to SirisOS, for any other screen that's showing the workout.
        guard Date().timeIntervalSince(lastVitals) >= 4 else { return }
        lastVitals = Date()
        let api = self.api
        Task { try? await api.sendVitals(session: id, heartRate: hr, energy: kcal) }
    }

    private func nudgeWeb() {
        model.web.run("window.dispatchEvent(new Event('sirisos:gym-pull'))")
    }

    // MARK: Workouts the Watch has ended

    private func remember(ended id: String, how: ActiveEnd) {
        var all = defaults.dictionary(forKey: "gym.endedOnWatch") as? [String: [String: Any]] ?? [:]
        guard all[id] == nil || how == .discarded else { return }
        all[id] = ["how": how.rawValue, "at": Date().timeIntervalSince1970]
        if all.count > 8, let oldest = all.min(by: { ($0.value["at"] as? Double ?? 0) < ($1.value["at"] as? Double ?? 0) }) { all[oldest.key] = nil }
        defaults.set(all, forKey: "gym.endedOnWatch")
    }

    private func endedOnWatch(_ id: String) -> (how: ActiveEnd, at: Date)? {
        guard let entry = (defaults.dictionary(forKey: "gym.endedOnWatch") as? [String: [String: Any]])?[id],
              let how = (entry["how"] as? String).flatMap(ActiveEnd.init(rawValue:)), let at = entry["at"] as? Double else { return nil }
        return (how, Date(timeIntervalSince1970: at))
    }
}
