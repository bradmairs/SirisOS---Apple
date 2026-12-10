import ActivityKit
import AppIntents
import Foundation
import SirisKit

/// 0.11.0: the SirisGym Live Activity, shared by the app (which starts, updates and acts on it) and the widget
/// extension (which draws it). What it shows is `GymActivityState`, worked out in SirisKit.
struct SirisGymAttributes: ActivityAttributes {
    typealias ContentState = GymActivityState
    var title: String
    var workoutID: String
}

/// What the Live Activity's buttons ask the app to do.
enum GymActivityAction: Sendable {
    case tick
    case weight(up: Bool)
}

/// The app sets this when it starts; a button's intent runs in the app, so it's there when it's needed.
enum GymActivityActions {
    @MainActor static var handler: ((GymActivityAction) async -> Void)?

    @MainActor static func run(_ action: GymActivityAction) async {
        await handler?(action)
    }
}

/// "Done": tick the set shown, at its weight and reps, and start the rest.
struct LogGymSetIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log the set"
    static var description = IntentDescription("Ticks the SirisGym set shown on the Lock Screen.")
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        await GymActivityActions.run(.tick)
        return .result()
    }
}

/// − and +: change the next set's weight by a plate step (2.5 kg or 5 lb).
struct ChangeGymWeightIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Change the weight"
    static var isDiscoverable = false

    @Parameter(title: "Heavier") var up: Bool

    init() {}
    init(up: Bool) { self.up = up }

    func perform() async throws -> some IntentResult {
        await GymActivityActions.run(.weight(up: up))
        return .result()
    }
}
