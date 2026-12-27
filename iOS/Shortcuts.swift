import AppIntents
import SirisKit
import UIKit
import UniformTypeIdentifiers

/// Siri and Shortcuts (0.3.0): "Send my health to SirisOS" runs without opening the app, and "Open SirisGym" goes
/// straight to the app's own screens.
struct SendHealthIntent: AppIntent {
    // 0.13.6: App Store Connect refuses "Apple" in a Siri shortcut's title or description (ITMS-90626).
    static let title: LocalizedStringResource = "Send Health to SirisOS"
    static let description = IntentDescription("Sends today's and yesterday's health and fitness to your SirisOS.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let health = HealthSync.shared
        guard health.connected else { return .result(dialog: "Connect Apple Health in the SirisOS app first.") }
        await health.sync(force: true)
        return .result(dialog: IntentDialog(stringLiteral: health.lastResult ?? "Sent."))
    }
}

struct OpenGymIntent: AppIntent {
    static let title: LocalizedStringResource = "Open SETSTRA"
    static let description = IntentDescription("Opens SETSTRA and the app's settings.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickAction.pending = QuickAction.native
        NotificationCenter.default.post(name: QuickAction.notification, object: QuickAction.native)
        return .result()
    }
}

/// 0.13.0: "Log a work trip": opens the trip screen, starting from the last odometer reading.
struct LogWorkTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a work trip"
    static let description = IntentDescription("Opens SirisOS's car logbook to log a work trip by its odometer readings.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickAction.pending = QuickAction.trip
        NotificationCenter.default.post(name: QuickAction.notification, object: QuickAction.trip)
        return .result()
    }
}

/// 0.13.0: a receipt for SirisAI to read into a car expense, without opening the app. In a Shortcut set to show in the
/// Share Sheet ("Receive images and PDFs"), it's the Share Sheet's "Car receipt"; on its own, it opens the camera.
struct CarReceiptIntent: AppIntent {
    static let title: LocalizedStringResource = "Read a car receipt"
    static let description = IntentDescription("SirisAI reads a fuel docket or receipt and adds it to your car logbook, marked to check.")

    // iOS 17: the type list is by identifier, as literals (the UTType form is iOS 18).
    @Parameter(title: "Receipt", supportedTypeIdentifiers: ["public.image", "com.adobe.pdf"])
    var file: IntentFile?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let file else {
            // iOS 17 has no way to ask to open the app part-way through, so say where the camera is.
            return .result(dialog: "Give it a photo or PDF of the receipt. To photograph one, press and hold the SirisOS icon and tap Car receipt.")
        }
        let isPDF = file.type?.conforms(to: .pdf) ?? file.filename.lowercased().hasSuffix(".pdf")
        var data = file.data
        if !isPDF, let image = UIImage(data: data), let jpeg = CarReceiptView.jpeg(image) { data = jpeg }
        guard data.count <= ReceiptUpload.maxBytes else { return .result(dialog: "That file is over 20 MB.") }
        let upload = ReceiptUpload(data: data, filename: isPDF ? file.filename : "receipt.jpg", type: isPDF ? "application/pdf" : "image/jpeg")
        let read = try await AppModel.shared.api.readCarReceipt(upload)
        return .result(dialog: IntentDialog(stringLiteral: read.summary))
    }
}

/// 0.29.0: the first step of the Shortcut that deletes filed receipts with no tap: look for new ones, and put the photos
/// that may go in the album. It throws when it can't be sure, which stops the Shortcut before it deletes anything.
struct CheckPhotoReceiptsIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Receipts from Photos"
    static let description = IntentDescription("Sends new receipts in your photos to SirisOS, and puts the photos of the ones it has safely filed in the album Filed by SirisOS.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let receipts = PhotoReceiptsSync.shared
        guard receipts.useAlbum else { throw PhotoReceiptsSync.Problem.off }
        try await receipts.sync(until: Date().addingTimeInterval(12))  // iOS gives this about half a minute
        return .result()
    }
}

/// 0.14.0: Work's Now tracker (SirisOS 12.37) from Siri, without opening the app. "Switch task" asks what to: a
/// codeword ("pump"), a job code or what it is. What was running is written down at that minute.
struct SwitchWorkTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch work task"
    static let description = IntentDescription("Starts timing a work task in SirisOS, or switches to it from the one running.")

    @Parameter(title: "Task", requestValueDialog: "What are you switching to?")
    var task: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = try await AppModel.shared.api.startTask(task)
        WorkLiveActivity.shared.show(state)
        return .result(dialog: IntentDialog(stringLiteral: state.summary))
    }
}

struct PauseWorkTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause the work timer"
    static let description = IntentDescription("Pauses the work task that's running in SirisOS, for lunch say. Resume starts it again.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = try await AppModel.shared.api.pauseTask()
        WorkLiveActivity.shared.show(state)
        return .result(dialog: IntentDialog(stringLiteral: state.summary))
    }
}

struct ResumeWorkTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume the work timer"
    static let description = IntentDescription("Starts the paused work task again in SirisOS.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = try await AppModel.shared.api.resumeTask()
        WorkLiveActivity.shared.show(state)
        return .result(dialog: IntentDialog(stringLiteral: state.summary))
    }
}

struct StopWorkTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop the work timer"
    static let description = IntentDescription("Stops the work task that's running in SirisOS and writes it to the timesheet notes.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = try await AppModel.shared.api.stopTask()
        WorkLiveActivity.shared.show(state)
        return .result(dialog: IntentDialog(stringLiteral: state.summary))
    }
}

/// 0.21.0: "Log fuel in SirisOS", at the pump: Siri asks for the litres, the cost and the odometer.
struct LogFuelIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a fill-up"
    static let description = IntentDescription("Adds a fuel fill-up to the car in SirisOS: the litres, the cost and the odometer.")

    @Parameter(title: "Litres", requestValueDialog: "How many litres?")
    var litres: Double

    @Parameter(title: "Cost", requestValueDialog: "What did it cost, in dollars?")
    var cost: Double

    @Parameter(title: "Odometer", requestValueDialog: "What's on the odometer? Say zero to leave it out.")
    var odometer: Double

    @Parameter(title: "Filled to the top", default: true)
    var full: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = AppModel.shared.api
        let fill = FillDraft(date: CarDay.string(Date()), litres: litres, amount: cost, km: odometer > 0 ? odometer : nil, full: full)
        if let problem = fill.problem(last: nil) { return .result(dialog: IntentDialog(stringLiteral: "Not saved. " + problem)) }
        do {
            try await api.addFill(fill)
        } catch {
            return .result(dialog: IntentDialog(stringLiteral: "Not saved. " + error.localizedDescription))
        }
        return .result(dialog: IntentDialog(stringLiteral: "Logged " + fill.summary))
    }
}

struct SirisOSShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SendHealthIntent(), phrases: ["Send my health to \(.applicationName)", "Sync \(.applicationName) health"],
                    shortTitle: "Send Health", systemImageName: "heart.text.square")
        AppShortcut(intent: OpenGymIntent(), phrases: ["Open SETSTRA in \(.applicationName)", "Open SirisGym in \(.applicationName)", "Start the gym in \(.applicationName)"],
                    shortTitle: "SETSTRA", systemImageName: "dumbbell")
        AppShortcut(intent: LogWorkTripIntent(), phrases: ["Log a work trip in \(.applicationName)", "Log a trip in \(.applicationName)"],
                    shortTitle: "Work Trip", systemImageName: "car")
        AppShortcut(intent: CarReceiptIntent(), phrases: ["Add a car receipt to \(.applicationName)", "Scan a fuel docket in \(.applicationName)"],
                    shortTitle: "Car Receipt", systemImageName: "doc.text.viewfinder")
        AppShortcut(intent: LogFuelIntent(), phrases: ["Log fuel in \(.applicationName)", "Log a fill-up in \(.applicationName)", "I filled up the car in \(.applicationName)"],
                    shortTitle: "Fill-up", systemImageName: "fuelpump")
        AppShortcut(intent: SwitchWorkTaskIntent(), phrases: ["Switch task in \(.applicationName)", "Start a work task in \(.applicationName)", "Switch work in \(.applicationName)"],
                    shortTitle: "Switch Task", systemImageName: "timer")
        AppShortcut(intent: PauseWorkTaskIntent(), phrases: ["Pause work in \(.applicationName)", "Pause the work timer in \(.applicationName)"],
                    shortTitle: "Pause Work", systemImageName: "cup.and.saucer")
        AppShortcut(intent: ResumeWorkTaskIntent(), phrases: ["Resume work in \(.applicationName)", "Resume the work timer in \(.applicationName)"],
                    shortTitle: "Resume Work", systemImageName: "play")
        AppShortcut(intent: StopWorkTaskIntent(), phrases: ["Stop work in \(.applicationName)", "Stop the work timer in \(.applicationName)"],
                    shortTitle: "Stop Work", systemImageName: "stop")
    }
}
