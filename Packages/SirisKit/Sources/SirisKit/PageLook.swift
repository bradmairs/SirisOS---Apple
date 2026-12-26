import Foundation

/// 0.28.1: whether what's in the web view is SirisOS, so a black or wrong page is opened again.
///
/// iOS drops the web page of an app in the background when it needs the memory. The app used to reload it and hope: a
/// reload that failed left a black screen, and reloading Health showed the server's own check as a line of text.
public enum PageLook: Equatable, Sendable {
    /// SirisOS, or a file of its own opened in place (a PDF).
    case good
    /// SirisOS's page with nothing drawn on it.
    case empty
    /// An answer from the server where a page should be.
    case notTheApp

    /// What the page says about itself, as JSON: evaluated in it.
    public static let script = """
    (function () {
      var root = document.getElementById("root");
      return JSON.stringify({ type: document.contentType || "", path: location.pathname || "", filled: !!(root && root.childElementCount) });
    })()
    """

    private struct Said: Decodable {
        let type: String
        let path: String
        let filled: Bool
    }

    /// Nil when it isn't an answer to `script`.
    public init?(said: String?) {
        guard let said, let page = try? JSONDecoder().decode(Said.self, from: Data(said.utf8)) else { return nil }
        self = Self.judge(type: page.type, path: page.path, filled: page.filled)
    }

    public static func judge(type: String, path: String, filled: Bool) -> PageLook {
        guard isPage(path) else { return .good }
        if isAnswer(type: type, path: path) { return .notTheApp }
        return type.hasPrefix("text/html") && !filled ? .empty : .good
    }

    /// JSON or plain text at a page's address. SirisOS before 12.91.2 answered /health like this.
    public static func isAnswer(type: String, path: String) -> Bool {
        isPage(path) && (type.hasPrefix("application/json") || type.hasPrefix("text/plain"))
    }

    /// One of SirisOS's screens, not its API, its API's documentation or a file.
    static func isPage(_ path: String) -> Bool {
        for other in ["/api", "/docs", "/redoc"] where path == other || path.hasPrefix(other + "/") { return false }
        return !(path.split(separator: "/").last ?? "").contains(".")
    }
}

/// 0.28.1: opening the page again, but not for ever: a page that keeps closing says so instead.
public struct PageReopens: Equatable, Sendable {
    private var times: [Date] = []
    public static let most = 3
    public static let within: TimeInterval = 60

    public init() {}

    public mutating func allow(now: Date = Date()) -> Bool {
        times = times.filter { now.timeIntervalSince($0) < Self.within }
        guard times.count < Self.most else { return false }
        times.append(now)
        return true
    }
}
