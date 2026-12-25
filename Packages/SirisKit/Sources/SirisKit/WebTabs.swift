import Foundation

/// 0.17.0: SirisOS's tab bar, drawn by the app in Liquid Glass (step 2 of Liquid Glass, SirisOS 12.47).
///
/// The app tells the page it draws the bar (`announce`, before the page runs). The page then shows no bar of its own and
/// posts `{type: "tabs", tabs: [{to, label, symbol, badge?}], active, hidden}` whenever they change; a tap here calls
/// `window.sirisosTab(to)` (`tapScript`). An older SirisOS never sends any, and keeps its own bar.
public struct WebTab: Equatable, Identifiable, Sendable {
    public let to: String
    public let label: String
    /// An SF Symbol name, chosen by SirisOS so a new tab needs no app update.
    public let symbol: String
    /// Why there's a dot on it ("2 waiting in the brain"), or nil.
    public let badge: String?
    public var id: String { to }

    public init(to: String, label: String, symbol: String = WebTabs.fallbackSymbol, badge: String? = nil) {
        self.to = to
        self.label = label
        self.symbol = symbol
        self.badge = badge
    }
}

public struct WebTabs: Equatable, Sendable {
    public var tabs: [WebTab]
    /// The tab you're on, or -1 (a screen that isn't on the bar).
    public var active: Int
    /// A workout, or a sheet, dialog or the menu open on the page: the bar gets out of the way.
    public var hidden: Bool
    /// 0.21.0: the page you're on, "/tasks" or "/tasks?new=1" (an older SirisOS doesn't say:
    /// then it's the active tab).
    public var path: String?

    public static let none = WebTabs(tabs: [], active: -1, hidden: true)
    public static let fallbackSymbol = "square.grid.2x2"
    /// More than this and iOS's tab bar folds the rest into "More" (0.17.1: five, as iOS's bar holds on a phone).
    public static let most = 5

    public init(tabs: [WebTab], active: Int, hidden: Bool, path: String? = nil) {
        self.path = path
        self.tabs = tabs
        self.active = tabs.indices.contains(active) ? active : -1
        self.hidden = hidden
    }

    /// From the page's message, or nil if it isn't one.
    public init?(message: [String: Any]) {
        guard message["type"] as? String == "tabs", let raw = message["tabs"] as? [Any] else { return nil }
        let tabs: [WebTab] = raw.prefix(Self.most).compactMap { item in
            guard let tab = item as? [String: Any], let to = tab["to"] as? String, to.hasPrefix("/"),
                  let label = tab["label"] as? String, !label.isEmpty else { return nil }
            let symbol = (tab["symbol"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? Self.fallbackSymbol
            let badge = (tab["badge"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return WebTab(to: to, label: label, symbol: symbol, badge: badge)
        }
        let active = message["active"] as? Int ?? (message["active"] as? NSNumber)?.intValue ?? -1
        self.init(tabs: tabs, active: active, hidden: message["hidden"] as? Bool ?? false,
                  path: message["path"] as? String)
    }

    /// The same tabs, out of sight (0.17.1: a page loading, or signed out), so iOS's bar isn't taken down and rebuilt.
    public var hiding: WebTabs { WebTabs(tabs: tabs, active: active, hidden: true, path: path) }

    /// 0.21.0: signed out: the same, and on no page, so none of the app's own screens covers the sign-in.
    public var signedOut: WebTabs { WebTabs(tabs: tabs, active: active, hidden: true) }

    /// 0.21.0: the app has its own Tasks screen for exactly this page. One that asks for more (a task to open, say)
    /// stays with SirisOS's.
    public var onTasks: Bool {
        if let path { return path == "/tasks" }
        return showing && tabs.indices.contains(active) && tabs[active].to == "/tasks"
    }

    /// 0.26.0: and its own Health screen, for the page itself. Its other tabs ("/health?view=log") stay with SirisOS's.
    public var onHealth: Bool { path == "/health" }

    /// Whether there's a bar to show.
    public var showing: Bool { !hidden && !tabs.isEmpty }

    /// Straight onto the tapped tab, before the page says so.
    public func choosing(_ to: String) -> WebTabs {
        WebTabs(tabs: tabs, active: tabs.firstIndex { $0.to == to } ?? active, hidden: hidden, path: to)
    }

    /// The tab under a finger `x` points along a bar `width` wide, the tabs sharing it evenly.
    public static func index(at x: Double, width: Double, count: Int) -> Int {
        guard count > 0, width > 0 else { return -1 }
        return min(count - 1, max(0, Int((x / width) * Double(count))))
    }

    /// Run before the page, so it never shows its own bar first.
    public static let announce = "window.sirisosApp = Object.assign(window.sirisosApp || {}, { tabs: true });"

    /// Run in the page when a tab is tapped.
    public static func tapScript(_ to: String) -> String {
        "window.sirisosTab && window.sirisosTab(\(jsString(to)));"
    }

    static func jsString(_ value: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [value])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}
