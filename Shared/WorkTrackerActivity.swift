import ActivityKit
import AppIntents
import Foundation
import SirisKit

/// 0.14.0: Work's Now tracker on the Lock Screen and in the Dynamic Island (SirisOS 12.38). The app starts, updates
/// and ends it; the widget extension draws it. What it shows is `TrackerActivityState`, worked out in SirisKit.
struct WorkTrackerAttributes: ActivityAttributes {
    typealias ContentState = TrackerActivityState
    var title: String
}

enum WorkActivityAction: Sendable {
    case pause
    case stop
}

/// The app sets this when it starts; a button's intent runs in the app.
enum WorkActivityActions {
    @MainActor static var handler: ((WorkActivityAction) async -> Void)?

    @MainActor static func run(_ action: WorkActivityAction) async {
        await handler?(action)
    }
}

struct PauseWorkTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause the work timer"
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkActivityActions.run(.pause)
        return .result()
    }
}

struct StopWorkTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop the work timer"
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        await WorkActivityActions.run(.stop)
        return .result()
    }
}
