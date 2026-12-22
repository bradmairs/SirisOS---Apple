import BackgroundTasks
import Foundation
import SirisKit
import UIKit
import UserNotifications

/// SirisOS's notifications as real iOS notifications (0.4.0, SirisOS 12.25).
///
/// SirisOS queues what it would have pushed to this iPhone, and this collects it: on opening the app, with iOS's
/// background refresh, and whenever Apple Health wakes the app. Inbox items keep their buttons (Done, In an hour,
/// Snooze, Dismiss), pressed straight from the notification. Tapping one opens its page in SirisOS.
@MainActor
final class Notifier: NSObject, ObservableObject {
    static let shared = Notifier()
    static let refreshTask = "com.bradmairs.sirisos.refresh"
    static let open = Notification.Name("SirisOSOpenPath")

    @Published private(set) var enabled: Bool
    @Published private(set) var topics: Set<String>
    @Published private(set) var lastCollected: Date?
    @Published var problem: String?
    @Published private(set) var testing = false
    @Published private(set) var testResult: String?
    /// 0.12.0: notifications come straight through Apple, not only when the app collects them.
    @Published private(set) var instant: Bool

    /// This phone's APNs token, once iOS has given it.
    private var pushToken: String? {
        get { defaults.string(forKey: "notify.apns") }
        set { defaults.set(newValue, forKey: "notify.apns") }
    }
    private static var pushEnvironment: String {
        #if DEBUG
        return "sandbox"  // a build from Xcode
        #else
        return "production"  // TestFlight and the App Store
        #endif
    }

    private let api = APIClient(store: KeychainCredentialStore())
    private let defaults = UserDefaults.standard
    private var collecting = false
    private var categories = Set<String>()

    private var lastSeq: Int {
        get { defaults.integer(forKey: "notify.seq") }
        set { defaults.set(newValue, forKey: "notify.seq") }
    }

    private override init() {
        enabled = defaults.bool(forKey: "notify.enabled")
        topics = Set(defaults.stringArray(forKey: "notify.topics") ?? NotificationTopic.allCases.map(\.rawValue))
        lastCollected = defaults.object(forKey: "notify.collected") as? Date
        instant = defaults.bool(forKey: "notify.instant")
        super.init()
    }

    /// Tell SirisOS what to send this phone, with its push token when there is one.
    @discardableResult
    private func register() async throws -> NotificationSettings {
        let settings = try await api.registerNotifications(topics: Array(topics).sorted(), label: UIDevice.current.name,
                                                           apns: pushToken, apnsEnv: Self.pushEnvironment)
        instant = settings.instant ?? false
        defaults.set(instant, forKey: "notify.instant")
        return settings
    }

    /// iOS gave the app its push token (at each launch, once notifications are on): pass it to SirisOS.
    /// 0.20.0: every launch, not only when it changed. SirisOS drops a token Apple refuses, and never got it back.
    func gotPushToken(_ data: Data) async {
        pushToken = PushToken.hex(data)
        guard enabled else { return }
        _ = try? await register()
    }

    /// At launch: handle taps and buttons, and keep background refresh booked.
    func start() {
        UNUserNotificationCenter.current().delegate = self
        restoreCategories()
        if enabled { UIApplication.shared.registerForRemoteNotifications() }  // 0.12.0: the push token, for instant ones
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTask, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in await Notifier.shared.backgroundRefresh(task) }
        }
        scheduleRefresh()
    }

    // MARK: Turning on and off

    /// 0.20.0: SirisOS's notifications are this app's now (web push is archived), so ask once, if iOS never has.
    private func askOnce() async {
        guard !enabled, !defaults.bool(forKey: "notify.asked"), await api.isPaired,
              await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined else { return }
        defaults.set(true, forKey: "notify.asked")
        await enable()
    }

    /// 0.20.0: a real notification from the server to this iPhone, and how it went.
    func test() async {
        testing = true
        defer { testing = false }
        do {
            let result = try await api.testNotification()
            instant = result.instant
            testResult = result.detail
            if !result.instant { await collect() }  // waiting in SirisOS's queue: bring it in now
        } catch {
            testResult = "Couldn't send one: \(error.localizedDescription) It needs SirisOS 12.55."
        }
    }

    func enable() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            guard granted else {
                problem = "Notifications are off for SirisOS in iOS Settings → Notifications → SirisOS."
                return
            }
            let settings = try await register()
            if lastSeq == 0 { lastSeq = settings.seq }  // start from now, not from whatever queued before
            enabled = true
            UIApplication.shared.registerForRemoteNotifications()
            problem = nil
            defaults.set(true, forKey: "notify.enabled")
            scheduleRefresh()
        } catch {
            problem = "Couldn't turn them on: \(error.localizedDescription)"
        }
    }

    func disable() async {
        try? await api.unregisterNotifications()
        enabled = false
        defaults.set(false, forKey: "notify.enabled")
    }

    func set(_ topic: NotificationTopic, on: Bool) async {
        if on { topics.insert(topic.rawValue) } else { topics.remove(topic.rawValue) }
        defaults.set(Array(topics), forKey: "notify.topics")
        if enabled { _ = try? await register() }
    }

    // MARK: Collecting

    /// Back in the app: tell SirisOS this is the device in use, collect, and clear the badge.
    func cameBack() async {
        await askOnce()
        guard enabled else { return }
        // 0.20.0: turned off in iOS Settings since: say so, rather than go quiet.
        let allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied
        problem = allowed ? nil : "Notifications are off for SirisOS in iOS Settings → Notifications → SirisOS."
        await api.markActive(label: UIDevice.current.name)
        await collect()
        try? await UNUserNotificationCenter.current().setBadgeCount(0)
        // 0.7.0: while the app is open, look every 30 seconds, not only when it comes back.
        foreground?.cancel()
        foreground = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { break }
                await self?.collect()
            }
        }
    }

    private var foreground: Task<Void, Never>?

    func collect() async {
        guard enabled, !collecting, await api.isPaired else { return }
        collecting = true
        defer { collecting = false }
        do {
            let batch = try await api.collectNotifications(after: lastSeq)
            if !batch.registered {  // turned off on the server (or a restored server): turn it back on
                try await register()
                return
            }
            let active = UIApplication.shared.applicationState == .active
            for item in batch.items {
                if item.pushed == true {  // 0.12.0: Apple already showed it; just learn its buttons
                    if let category = item.category, let actions = item.actions { registerCategory(category, actions) }
                    continue
                }
                await show(item, quietly: active)
            }
            if !batch.items.isEmpty && !active {
                let shown = await UNUserNotificationCenter.current().deliveredNotifications().count
                try? await UNUserNotificationCenter.current().setBadgeCount(shown)
            }
            lastSeq = batch.seq
            lastCollected = Date()
            defaults.set(lastCollected, forKey: "notify.collected")
        } catch {
            // Offline: next time.
        }
    }

    private func show(_ item: AppNotification, quietly: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body ?? ""
        content.sound = quietly ? nil : .default
        content.threadIdentifier = item.tag ?? item.key ?? "sirisos"
        content.interruptionLevel = item.urgency == "high" ? .timeSensitive : item.urgency == "very-low" ? .passive : .active
        var info: [String: Any] = ["url": item.url ?? "/"]
        if let token = item.token { info["token"] = token }
        content.userInfo = info
        if let category = item.category, let actions = item.actions {
            registerCategory(category, actions)
            content.categoryIdentifier = category
        }
        // The same key replaces the one before (a newer "app is down" for the same app), as the tag does on the web.
        let request = UNNotificationRequest(identifier: item.tag ?? item.key ?? "sirisos-\(item.seq)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func registerCategory(_ id: String, _ actions: [AppNotification.Action]) {
        guard !categories.contains(id) else { return }
        categories.insert(id)
        // 0.12.0: kept, so a notification straight from Apple has its buttons after the app restarts.
        var saved = defaults.dictionary(forKey: "notify.categories") as? [String: [[String]]] ?? [:]
        saved[id] = actions.map { [$0.action, $0.title] }
        defaults.set(saved, forKey: "notify.categories")
        install(id, actions)
    }

    private func restoreCategories() {
        var saved = defaults.dictionary(forKey: "notify.categories") as? [String: [[String]]] ?? [:]
        for actions in AppNotification.known {  // 0.21.0
            saved[AppNotification.category(actions)] = actions.map { [$0.action, $0.title] }
        }
        let restored = saved.filter { !categories.contains($0.key) }.map { id, pairs in
            Self.category(id, pairs.compactMap { $0.count == 2 ? AppNotification.Action(action: $0[0], title: $0[1]) : nil })
        }
        guard !restored.isEmpty else { return }
        categories.formUnion(restored.map(\.identifier))
        UNUserNotificationCenter.current().getNotificationCategories { existing in
            let ids = Set(restored.map(\.identifier))
            UNUserNotificationCenter.current().setNotificationCategories(existing.filter { !ids.contains($0.identifier) }.union(restored))
        }
    }

    private static func category(_ id: String, _ actions: [AppNotification.Action]) -> UNNotificationCategory {
        let buttons = actions.map { a in
            UNNotificationAction(identifier: a.action, title: a.title, options: a.action == "dismiss" ? [.destructive] : [])
        }
        return UNNotificationCategory(identifier: id, actions: buttons, intentIdentifiers: [])
    }

    private func install(_ id: String, _ actions: [AppNotification.Action]) {
        let category = Self.category(id, actions)
        UNUserNotificationCenter.current().getNotificationCategories { existing in
            UNUserNotificationCenter.current().setNotificationCategories(existing.filter { $0.identifier != id }.union([category]))
        }
    }

    // MARK: In the background

    /// iOS's background refresh: notifications, then Apple Health. iOS picks the time (often within the hour).
    private func backgroundRefresh(_ task: BGAppRefreshTask) async {
        scheduleRefresh()
        let work = Task { @MainActor in
            await collect()
            await HealthSync.shared.syncIfDue()
        }
        task.expirationHandler = { work.cancel() }
        await work.value
        task.setTaskCompleted(success: true)
    }

    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    /// In the app, SirisOS shows its own banners, so these stay in the list only. A test (0.20.0) shows, as it's asked for here.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        notification.request.content.threadIdentifier == "test" ? [.banner, .list, .sound] : [.list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let url = info["url"] as? String ?? "/"
        let token = info["token"] as? String
        let action = response.actionIdentifier
        await MainActor.run {
            if action == UNNotificationDefaultActionIdentifier {
                NotificationCenter.default.post(name: Notifier.open, object: url)
            }
        }
        guard let token, action != UNNotificationDefaultActionIdentifier, action != UNNotificationDismissActionIdentifier else { return }
        _ = try? await APIClient(store: KeychainCredentialStore()).pressNotificationAction(token: token, action: action)
    }
}
