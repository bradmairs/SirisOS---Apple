import Foundation

/// 0.13.1: what the app remembers between launches about the session it gave SirisOS's page.
///
/// The page keeps its session in the web view's own storage, which lasts between launches. While that session is good
/// for a while yet (and for the same server), the app opens the page at once and gets a new session alongside, instead
/// of waiting for one before showing anything.
public struct PageSession: Codable, Equatable, Sendable {
    public let server: String
    public let until: Date

    public init(server: URL, until: Date) {
        self.server = server.absoluteString
        self.until = until
    }

    /// Opening the page on it needs a couple of minutes to spare, and the same server.
    public static let margin: TimeInterval = 120

    public func usable(for server: URL, now: Date = Date()) -> Bool {
        self.server == server.absoluteString && until.timeIntervalSince(now) > Self.margin
    }

    static let key = "web.pageSession"

    public static func load(from defaults: UserDefaults = .standard) -> PageSession? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PageSession.self, from: data)
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    public static func forget(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
