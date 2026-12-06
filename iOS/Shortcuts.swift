import AppIntents
import SirisKit

/// Siri and Shortcuts (0.3.0): "Send my health to SirisOS" runs without opening the app, and "Open SirisGym" goes
/// straight to the app's own screens.
struct SendHealthIntent: AppIntent {
    static let title: LocalizedStringResource = "Send Apple Health to SirisOS"
    static let description = IntentDescription("Sends today's and yesterday's Apple Health and Fitness to your SirisOS.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let health = HealthSync.shared
        guard health.connected else { return .result(dialog: "Connect Apple Health in the SirisOS app first.") }
        await health.sync(force: true)
        return .result(dialog: IntentDialog(stringLiteral: health.lastResult ?? "Sent."))
    }
}

struct OpenGymIntent: AppIntent {
    static let title: LocalizedStringResource = "Open SirisGym"
    static let description = IntentDescription("Opens SirisGym and the app's settings.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickAction.pending = QuickAction.native
        NotificationCenter.default.post(name: QuickAction.notification, object: QuickAction.native)
        return .result()
    }
}

struct SirisOSShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SendHealthIntent(), phrases: ["Send my health to \(.applicationName)", "Sync \(.applicationName) health"],
                    shortTitle: "Send Health", systemImageName: "heart.text.square")
        AppShortcut(intent: OpenGymIntent(), phrases: ["Open SirisGym in \(.applicationName)", "Start the gym in \(.applicationName)"],
                    shortTitle: "SirisGym", systemImageName: "dumbbell")
    }
}
