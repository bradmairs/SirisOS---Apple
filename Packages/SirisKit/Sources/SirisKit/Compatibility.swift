import Foundation

/// Which SirisOS this app works with, and whether either side needs updating.
///
/// The app and the server ship separately (TestFlight and `make update`), so each tells the other its
/// version when the app signs in (SirisOS 12.22). SirisOS's docs/apple-app.md has the rules.
public enum Compatibility {
    /// The oldest SirisOS this app works with. Raise it when the app starts using something newer on the server.
    public static let minimumServer = "12.26.0"  // the SirisGym workout in progress, shared (/api/v1/gym/active)

    /// This app's version (CFBundleShortVersionString), "0.0.0" in tests.
    public static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    public enum Verdict: Equatable, Sendable {
        case fine
        case updateServer(needs: String, has: String)
        case updateApp(needs: String, has: String)

        public var message: String? {
            switch self {
            case .fine: return nil
            case let .updateServer(needs, has):
                return "SirisOS on the server is \(has); this app needs \(needs) or later. Update it (make update, or Update now in SirisOS)."
            case let .updateApp(needs, has):
                return "This app is \(has); your SirisOS needs \(needs) or later. Update it from TestFlight."
            }
        }
    }

    public static func check(server: String?, appMinimum: String?, app: String = appVersion, minimumServer: String = minimumServer) -> Verdict {
        if let server, Version(server) < Version(minimumServer) { return .updateServer(needs: minimumServer, has: server) }
        if let appMinimum, Version(app) < Version(appMinimum) { return .updateApp(needs: appMinimum, has: app) }
        return .fine
    }
}

/// "12.21.0" as numbers, so 12.10 sorts after 12.9.
public struct Version: Comparable, Sendable, CustomStringConvertible {
    public let parts: [Int]
    public let description: String

    public init(_ text: String) {
        description = text
        parts = text.trimmingCharacters(in: .whitespaces).split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func < (a: Version, b: Version) -> Bool {
        let n = max(a.parts.count, b.parts.count)
        for i in 0..<n {
            let x = i < a.parts.count ? a.parts[i] : 0
            let y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    public static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }
}

/// SirisOS's own update check (GET /api/v1/updates): the running version against main's on GitHub.
public struct ServerUpdates: Decodable, Sendable {
    public var current: String
    public var latest: String?
    public var newer: Bool
    public var headline: String?
}

/// What the server said about versions when this app last signed in.
public struct ServerInfo: Equatable, Sendable {
    public var serverVersion: String?
    public var appMinVersion: String?
    public var appVersion: String = Compatibility.appVersion

    public var verdict: Compatibility.Verdict { Compatibility.check(server: serverVersion, appMinimum: appMinVersion, app: appVersion) }
}
