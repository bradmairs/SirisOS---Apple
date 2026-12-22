import Foundation

/// SirisOS's notifications for this iPhone (0.4.0, SirisOS 12.25). Web Push can't reach a web view, so SirisOS keeps a
/// queue for each paired iPhone and the app collects it. 0.12.0 (SirisOS 12.32): with an APNs key on the server, each
/// one also comes straight through Apple, and is marked `pushed` so collecting doesn't show it again.
public struct AppNotification: Decodable, Equatable, Sendable, Identifiable {
    public struct Action: Decodable, Equatable, Sendable {
        public let action: String
        public let title: String

        public init(action: String, title: String) {
            self.action = action
            self.title = title
        }
    }

    public let seq: Int
    public let title: String
    public let body: String?
    public let url: String?
    public let key: String?
    public let tag: String?
    public let urgency: String?
    public let actions: [Action]?
    /// The signed token the buttons are pressed with (`POST /api/v1/push/act`).
    public let token: String?
    /// 0.12.0: Apple has already shown it.
    public let pushed: Bool?

    public var id: Int { seq }

    /// 0.21.0: buttons known from the start. The app learns the others from the queue, but one that comes straight from
    /// Apple before its first time in the queue would have none, and this one comes once a morning (SirisOS's "How
    /// rested do you feel?").
    public static let known: [[Action]] = [
        [Action(action: "rested-5", title: "Great"), Action(action: "rested-4", title: "Rested"), Action(action: "rested-3", title: "OK"),
         Action(action: "rested-2", title: "Tired"), Action(action: "rested-1", title: "Exhausted")],
    ]

    public static func category(_ actions: [Action]) -> String {
        "sirisos." + actions.map(\.action).joined(separator: ".")
    }

    /// Notifications with the same buttons share a category, named by their actions ("done.later.snooze").
    public var category: String? {
        guard let actions, !actions.isEmpty, token != nil else { return nil }
        return Self.category(actions)
    }
}

public struct NotificationBatch: Decodable, Equatable, Sendable {
    public let registered: Bool
    public let items: [AppNotification]
    public let seq: Int
}

public struct NotificationSettings: Decodable, Equatable, Sendable {
    public let registered: Bool
    public let topics: [String]
    public let seq: Int
    /// 0.12.0: they come straight through Apple (the server has an APNs key and this phone's push token).
    public let instant: Bool?
}

/// 0.20.0: how a test went (SirisOS 12.55), with what to do about it in words.
public struct NotificationTest: Decodable, Equatable, Sendable {
    public let sent: Bool
    public let instant: Bool
    public let detail: String
}

/// 0.12.0: the phone's APNs device token, as SirisOS wants it.
public enum PushToken {
    public static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}

/// The topics SirisOS sends, in the words the app shows.
public enum NotificationTopic: String, CaseIterable, Sendable {
    case inbox, brief, gym, home, nudges, career, apps

    public var title: String {
        switch self {
        case .inbox: return "Inbox: urgent and needs a look"
        case .brief: return "Daily brief"
        case .gym: return "SirisGym"
        case .home: return "Home jobs, network and power"
        case .nudges: return "Nudges and wind-down"
        case .career: return "Career goals and CPD"
        case .apps: return "A Siris app goes down"
        }
    }
}

extension APIClient {
    public func notificationSettings() async throws -> NotificationSettings { try await get("/api/v1/push/app") }

    /// `apns` is the phone's push token (hex) and `apnsEnv` "production" (TestFlight, App Store) or "sandbox" (Xcode).
    public func registerNotifications(topics: [String], label: String, apns: String? = nil, apnsEnv: String? = nil) async throws -> NotificationSettings {
        let body = TopicsIn(topics: topics, label: label, apns: apns, apns_env: apns == nil ? nil : apnsEnv)
        return try await Self.decoder.decode(NotificationSettings.self, from: request("PUT", "/api/v1/push/app", body: Self.encoder.encode(body)))
    }

    /// 0.20.0: a real notification to this iPhone (SirisOS 12.55).
    public func testNotification() async throws -> NotificationTest {
        try await Self.decoder.decode(NotificationTest.self, from: request("POST", "/api/v1/push/app/test", body: nil))
    }

    public func unregisterNotifications() async throws {
        _ = try await request("DELETE", "/api/v1/push/app", body: nil)
    }

    /// What's waiting after the last one shown.
    public func collectNotifications(after seq: Int) async throws -> NotificationBatch {
        try await get("/api/v1/push/app/collect?after=\(seq)")
    }

    /// A notification's button (Done, In an hour…), with its own token: no sign-in needed, as on the /act page.
    @discardableResult
    public func pressNotificationAction(token: String, action: String) async throws -> String? {
        let data = try await request("POST", "/api/v1/push/act", body: Self.encoder.encode(["token": token, "action": action]))
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
    }

    /// The app is open: SirisOS sends to the device used last, and this is it (`app:<device id>`).
    public func markActive(label: String) async {
        guard let id = credentials?.deviceID else { return }
        let device = "app-" + String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }.prefix(70))
        let body = try? Self.encoder.encode(["device": device, "endpoint": "app:\(id)", "label": label])
        _ = try? await request("POST", "/api/v1/push/active", body: body)
    }
}

struct TopicsIn: Encodable {
    let topics: [String]
    let label: String
    let apns: String?
    let apns_env: String?
}
