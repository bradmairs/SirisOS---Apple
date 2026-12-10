import ActivityKit
import Foundation
import SirisKit

/// 0.11.0: the SirisGym workout in progress on the Lock Screen and in the Dynamic Island.
///
/// Started when a workout is going (from the app, the Watch or the PC) and the app is open; updated whenever the
/// app reads the workout; ended when it's finished or discarded. Its buttons tick the set shown or change its weight
/// on SirisOS, so the Watch and the web app follow. Turn Live Activities off in Settings → SirisOS.
@MainActor
final class GymLiveActivity {
    static let shared = GymLiveActivity()

    private var shown: GymActivityState?
    private var working = false
    /// Workouts already put on the Lock Screen this time the app's running: one you swipe away stays away.
    private var started: Set<String> = []

    func install() {
        GymActivityActions.handler = { [weak self] action in await self?.act(action) }
    }

    private var current: Activity<SirisGymAttributes>? { Activity<SirisGymAttributes>.activities.first }

    /// The workout as SirisOS has it now: show it, or end the activity when there's none.
    func show(_ doc: ActiveWorkout?, unit: String) {
        let state = doc.flatMap { GymActivity.state($0, unit: unit) }
        guard let doc, let state, let id = doc.id, !doc.isEditing, fresh(doc) else {
            end()
            return
        }
        if let activity = current, activity.attributes.workoutID == id {
            guard state != shown else { return }
            shown = state
            Task { await activity.update(Self.content(state)) }
            return
        }
        end()
        guard !started.contains(id), ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let title = doc.session?["title"]?.string ?? "SirisGym"
        do {
            _ = try Activity.request(attributes: SirisGymAttributes(title: title, workoutID: id),
                                     content: Self.content(state), pushType: nil)
            started.insert(id)
            shown = state
        } catch {
            // Started from the background, or turned off: it's tried again next time the app reads the workout.
        }
    }

    #if DEBUG
    /// Debug builds: launched with `-LiveActivityPreview`, put a made-up resting workout on the Lock Screen and in the
    /// Dynamic Island, to check their layout in the simulator.
    func preview() {
        let state = GymActivityState(exercise: "Arnold Press", set: 2, sets: 3, weight: 24, reps: 10, unit: "kg",
                                     restUntil: Date().addingTimeInterval(95), restNext: "Arnold Press, set 2", done: 4, total: 15)
        _ = try? Activity.request(attributes: SirisGymAttributes(title: "Push day", workoutID: "preview"),
                                  content: Self.content(state), pushType: nil)
    }
    #endif

    /// 0.12.5: the activity goes stale when the rest ends, so the Dynamic Island swaps the countdown for the dumbbell
    /// then, even with the app closed.
    private static func content(_ state: GymActivityState) -> ActivityContent<GymActivityState> {
        ActivityContent(state: state, staleDate: state.restUntil.flatMap { $0 > Date() ? $0 : nil })
    }

    func end() {
        shown = nil
        for activity in Activity<SirisGymAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// A workout left open from another day isn't put on the Lock Screen.
    private func fresh(_ doc: ActiveWorkout) -> Bool {
        guard let started = doc.session?["started_at"]?.string.flatMap(GymTime.date) else { return false }
        return Date().timeIntervalSince(started) < GymSync.fresh
    }

    /// A button on the Lock Screen: tick the set or change its weight, on SirisOS's copy.
    func act(_ action: GymActivityAction) async {
        guard !working else { return }
        working = true
        defer { working = false }
        let model = AppModel.shared
        for _ in 0..<2 {
            guard let doc = try? await model.api.activeWorkout() else { return }
            let change: (session: JSONValue, rest: JSONValue?)?
            switch action {
            case .tick:
                change = GymActivity.tick(doc)
            case .weight(let up):
                let step = GymActivity.step(unit: model.gymUnit)
                change = GymActivity.changeWeight(doc, by: up ? step : -step).map { ($0, doc.rest) }
            }
            guard let change else {
                show(doc, unit: model.gymUnit)
                return
            }
            do {
                let saved = try await model.api.putActiveWorkout(session: change.session, rest: change.rest, base: doc.rev, by: "lock-screen")
                show(saved, unit: model.gymUnit)
                model.web.run("window.dispatchEvent(new Event('sirisos:gym-pull'))")
                model.gymSync.lookSoon()  // and on to the Watch
                return
            } catch APIError.server(409, _) {
                continue  // changed somewhere else at the same moment: read it again
            } catch {
                return
            }
        }
    }
}
