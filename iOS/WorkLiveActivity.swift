import ActivityKit
import Foundation
import SirisKit

/// 0.14.0: what's running on Work's Now tracker, on the Lock Screen and in the Dynamic Island.
///
/// Shown whenever the app reads the tracker (opening the app, coming back to it, Siri, the activity's own buttons) and
/// something is running; ended when nothing is. Its Pause and Stop buttons act on SirisOS, so the web page follows.
@MainActor
final class WorkLiveActivity {
    static let shared = WorkLiveActivity()

    private var shown: TrackerActivityState?

    func install() {
        WorkActivityActions.handler = { [weak self] action in await self?.act(action) }
    }

    private var current: Activity<WorkTrackerAttributes>? { Activity<WorkTrackerAttributes>.activities.first }

    /// Read the tracker and show it.
    func refresh() async {
        guard await AppModel.shared.api.isPaired, let state = try? await AppModel.shared.api.tracker() else { return }
        show(state)
    }

    func show(_ tracker: TrackerState) {
        guard let state = tracker.activity else {
            end()
            return
        }
        if let activity = current {
            guard state != shown else { return }
            shown = state
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            _ = try Activity.request(attributes: WorkTrackerAttributes(title: "Work"), content: ActivityContent(state: state, staleDate: nil), pushType: nil)
            shown = state
        } catch {
            // From the background, or turned off: tried again next time the app reads the tracker.
        }
    }

    func end() {
        shown = nil
        for activity in Activity<WorkTrackerAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func act(_ action: WorkActivityAction) async {
        let api = AppModel.shared.api
        let state: TrackerState?
        switch action {
        case .pause: state = try? await api.pauseTask()
        case .stop: state = try? await api.stopTask()
        }
        if let state { show(state) } else { await refresh() }
    }
}
