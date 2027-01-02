import Combine
import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit
import SirisKit

@main
struct SirisGymWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @StateObject private var model = WatchModel.shared
    @StateObject private var wrist = WristModel.shared
    @Environment(\.scenePhase) private var phase

    /// 0.31.0: SirisOS's home screen, with its pages on top. A workout takes the whole screen, wherever you were.
    private var screen: some View {
        NavigationStack(path: $wrist.path) {
            WatchRootView().navigationDestination(for: WristPage.self) { WristPageView(page: $0) }
        }
        .environmentObject(model)
        .environmentObject(wrist)
        .onChange(of: model.workout?.id) { _, id in if id != nil { wrist.path = [] } }
        .onChange(of: phase, initial: true) { _, now in
            if now == .active { Task { await wrist.refresh() } }
        }
        .onOpenURL { url in  // a tap on the watch face
            if model.workout == nil { wrist.path = WristPage(url).map { [$0] } ?? [] }
        }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-RestPreview") {
                RestPreview().environmentObject(model)   // 0.12.1: the rest screen on its own, to check its layout in the simulator
            } else {
                screen
            }
            #else
            screen
            #endif
        }
    }
}

/// 0.5.0: the iPhone starts SirisGym on the Watch when a workout is started on the phone.
final class WatchDelegate: NSObject, WKApplicationDelegate {
    /// 0.31.0: watchOS can start the app in the background with new numbers for the watch face: be listening.
    func applicationDidFinishLaunching() {
        MainActor.assumeIsolated { _ = WatchModel.shared }
    }

    /// 0.31.0: what the iPhone sent arrives through WatchConnectivity; give it a moment to land, then say we're done.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard task is WKWatchConnectivityRefreshBackgroundTask else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            Task { @MainActor in
                for _ in 0..<20 where WCSession.default.activationState != .activated || WCSession.default.hasContentPending {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WatchModel.shared.startFromPhone() }
    }

    /// 0.12.2: watchOS relaunches a workout app that closed with its Health workout still going, and says so here.
    /// Pick the workout up again at once, so SirisGym is back on the screen rather than the watch face.
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await WatchModel.shared.recoverWorkout() }
    }
}

/// The Watch's state: today's plan from the iPhone, the workout in progress, and its rest haptic.
@MainActor
final class WatchModel: ObservableObject {
    static let shared = WatchModel()
    @Published var plan: GymPlan?
    @Published var unit = "kg"
    @Published var workout: Workout? { didSet { saveWorkout(); sendLive() } }
    @Published var finished: GymSession?

    let health = WorkoutManager()
    let connector = WatchConnector()
    private var restHaptic: Task<Void, Never>?
    private var healthChanges: AnyCancellable?
    private var beats: AnyCancellable?
    private var lastBeatSent = Date.distantPast
    private let defaults = UserDefaults.standard
    private var waitingForPhone: Task<Void, Never>?
    /// The last workout ended here, so the iPhone can't start it again if it missed the news.
    private var lastEnded: (id: String, how: ActiveEnd)? {
        get {
            guard let id = defaults.string(forKey: "ended.id"), let how = defaults.string(forKey: "ended.how").flatMap(ActiveEnd.init(rawValue:)) else { return nil }
            return (id, how)
        }
        set {
            defaults.set(newValue?.id, forKey: "ended.id")
            defaults.set(newValue?.how.rawValue, forKey: "ended.how")
        }
    }

    private init() {
        plan = WatchMessage.decode(GymPlan.self, defaults.data(forKey: WatchMessage.planKey))
        unit = defaults.string(forKey: WatchMessage.unitKey) ?? "kg"
        workout = WatchMessage.decode(Workout.self, defaults.data(forKey: "workout"))
        connector.onContext = { [weak self] plan, unit in
            Task { @MainActor in self?.receive(plan: plan, unit: unit) }
        }
        connector.onRemote = { [weak self] message in
            let copy = message
            Task { @MainActor in await self?.receiveRemote(copy) }
        }
        connector.onWrist = { message in  // 0.31.0
            let copy = message  // property-list values only
            Task { @MainActor in WristModel.shared.received(copy) }
        }
        connector.activate()
        if workout != nil { Task { await recoverWorkout() } }  // the app was closed mid-workout
        // The heart rate lives on the workout manager: redraw when it changes.
        healthChanges = health.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        // 0.4.0: heart rate to the iPhone's live screen, every 5 seconds at most.
        beats = health.$heartRate.sink { [weak self] bpm in
            Task { @MainActor in self?.sendBeat(bpm) }
        }
        connector.onReachable = { [weak self] in
            Task { @MainActor in self?.sendLive() }
        }
        // 0.6.0: if the Health workout stops while you're still training, start it again, so SirisGym stays on the
        // screen until you finish.
        health.onStopped = { [weak self] in
            Task { @MainActor in await self?.keepOpen() }
        }
    }

    /// The app was closed mid-workout (0.12.2): the same Health workout if watchOS kept it, else a new one, so the
    /// workout carries on and SirisGym stays on the screen. Before 0.12.2 nothing started a new one when there was
    /// nothing to recover, and the Watch went to the watch face for the rest of the workout.
    func recoverWorkout() async {
        // Once at a time: the launch and watchOS's recovery call can both ask, and two at once could start a second workout.
        if let recovering { return await recovering.value }
        let task = Task { @MainActor in
            await health.recover()
            await keepOpen()
        }
        recovering = task
        await task.value
        recovering = nil
    }

    private var recovering: Task<Void, Never>?

    /// Start the Health workout again if it isn't running and a workout is going (0.6.0).
    func keepOpen() async {
        guard workout != nil, !health.isRunning else { return }
        await health.requestAuthorization()
        try? await health.start(at: Date())
    }

    /// The whole workout to the iPhone, when it changes or the iPhone comes into reach.
    func sendLive() {
        guard let workout else { return }
        connector.sendLive(WatchMessage.live(workout, heartRate: health.heartRate, energy: health.energy, at: Date()))
    }

    // MARK: From the iPhone (0.5.0)

    /// The iPhone opened SirisGym into a workout: start the Health workout now (that keeps the app running), and
    /// the workout itself follows. If it never does, nothing is saved.
    func startFromPhone() async {
        guard workout == nil, !health.isRunning else { return }
        await health.requestAuthorization()
        try? await health.start(at: Date())
        waitingForPhone?.cancel()
        waitingForPhone = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.workout == nil else { return }
            await self.health.end(at: Date(), save: false)
        }
    }

    func receiveRemote(_ message: [String: Any]) async {
        if let id = message[WatchMessage.endKey] as? String {
            await endFromPhone(id, how: ActiveEnd(rawValue: message[WatchMessage.howKey] as? String ?? "") ?? .finished)
            return
        }
        guard let remote = WatchMessage.decode(Workout.self, message[WatchMessage.remoteKey]) else { return }
        if let ended = lastEnded, ended.id == remote.id {  // already ended here: say so again
            connector.sendLive(WatchMessage.ended(ended.id, how: ended.how))
            return
        }
        waitingForPhone?.cancel()
        if let mine = workout {
            workout = mine.adopting(remote)  // changed on the phone: show it, staying on this exercise
            scheduleRestHaptic()
        } else {
            finished = nil
            workout = remote  // started on the phone
            await health.requestAuthorization()
            try? await health.start(at: Date())
            sendLive()
        }
    }

    /// Finished or discarded on the phone. A finished one is saved to Health here; SirisOS already has the workout.
    private func endFromPhone(_ id: String, how: ActiveEnd) async {
        guard var done = workout, done.id == id else { return }
        restHaptic?.cancel()
        let now = Date()
        done.finish(at: now)
        lastEnded = (id, how)
        workout = nil
        await health.end(at: now, save: how == .finished)
        if how == .finished, !done.session.entries.isEmpty { finished = done.session }
        connector.sendLive(WatchMessage.ended(id, how: how))
    }

    private func sendBeat(_ bpm: Double) {
        guard let workout, bpm > 0, Date().timeIntervalSince(lastBeatSent) >= 5 else { return }
        lastBeatSent = Date()
        connector.sendLive(WatchMessage.beat(bpm, energy: health.energy, workoutID: workout.id, at: lastBeatSent))
    }

    func receive(plan: GymPlan?, unit: String?) {
        self.plan = plan
        if let unit { self.unit = unit }
        defaults.set(plan.flatMap { WatchMessage.encode($0) }, forKey: WatchMessage.planKey)
        defaults.set(self.unit, forKey: WatchMessage.unitKey)
    }

    func start() async {
        guard let plan else { return }
        let now = Date()
        finished = nil
        workout = Workout(plan: plan, startedAt: now)
        await health.requestAuthorization()
        try? await health.start(at: now)  // no heart rate is better than no workout
    }

    func logSet(weight: Double?, reps: Int?) {
        workout?.logSet(weight: weight, reps: reps, at: Date())
        scheduleRestHaptic()
    }

    /// 0.8.0: the next set's numbers, changed here before it's done.
    func setNext(weight: Double?, reps: Int) {
        workout?.setNext(weight: weight, reps: reps)
    }

    func undo() {
        workout?.undoLastSet()
        restHaptic?.cancel()
    }

    func skipRest() {
        workout?.skipRest()
        restHaptic?.cancel()
    }

    func jump(to index: Int) {
        workout?.jump(to: index)
        restHaptic?.cancel()
    }

    /// End the workout, save it to Health, and hand it to the iPhone to send on to SirisOS.
    func finish() async {
        guard var done = workout else { return }
        restHaptic?.cancel()
        let now = Date()
        done.finish(at: now)
        await health.end(at: now)
        let session = done.session
        lastEnded = (done.id, session.entries.isEmpty ? .discarded : .finished)
        if !session.entries.isEmpty { connector.send(session) }
        connector.sendLive(WatchMessage.ended(done.id, how: session.entries.isEmpty ? .discarded : .finished))
        finished = session
        workout = nil
    }

    func discard() async {
        restHaptic?.cancel()
        if let id = workout?.id {
            lastEnded = (id, .discarded)
            connector.sendLive(WatchMessage.ended(id, how: .discarded))
        }
        await health.end(at: Date(), save: false)
        workout = nil
    }

    private func scheduleRestHaptic() {
        restHaptic?.cancel()
        guard let until = workout?.rest?.until else { return }
        restHaptic = Task { [weak self] in
            let wait = until.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled, let self, self.workout?.rest?.until == until else { return }
            Haptics.restOver()
        }
    }

    private func saveWorkout() {
        defaults.set(workout.flatMap { WatchMessage.encode($0) }, forKey: "workout")
    }
}

#if DEBUG
/// The rest screen as it shows mid-workout (a page in the workout's TabView), with made-up numbers: launch the Watch app
/// in the simulator with `-RestPreview`.
private struct RestPreview: View {
    private let rest: Workout.Rest = {
        let json = #"{"until": \#(Date().addingTimeInterval(72).timeIntervalSinceReferenceDate), "next": "Arnold Press, set 2: 24 kg"}"#
        return try! JSONDecoder().decode(Workout.Rest.self, from: Data(json.utf8))  // swiftlint:disable:this force_try
    }()

    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            Text("Controls").tag(-1)
            RestView(rest: rest, upNext: UpNext(exercise: "Arnold Press", set: "Set 2 of 3 · 24 kg × 10"), heartRate: 89, energy: 12).tag(0)
            Text("Exercises").tag(1)
        }
        .tabViewStyle(.page)
        .containerBackground(Siris.glow(Siris.mint), for: .tabView)
    }
}
#endif
