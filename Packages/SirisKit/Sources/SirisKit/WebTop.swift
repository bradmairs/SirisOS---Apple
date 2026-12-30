import Foundation

/// 0.30.0: the buttons of SirisOS's top bar (the menu, ask, talk, capture, search), drawn by the app in Apple's Liquid Glass.
///
/// As with the tab bar (`WebTabs`): the app says it draws them (`announce`, before the page runs), and the page posts
/// `{type: "top", buttons: [{id, label, symbol, leading?}], middle, side, hidden}` whenever they change. A tap here calls
/// `window.sirisosTop(id)`, which presses the page's own button, so what they do stays in SirisOS. An older SirisOS never
/// sends any and keeps its own.
public struct WebTopButton: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    /// An SF Symbol name, chosen by SirisOS so a new button needs no app update.
    public let symbol: String
    /// On the left, by itself (the menu). The rest share one piece of glass on the right.
    public let leading: Bool

    public init(id: String, label: String, symbol: String, leading: Bool = false) {
        self.id = id
        self.label = label
        self.symbol = symbol
        self.leading = leading
    }
}

public struct WebTop: Equatable, Sendable {
    public var buttons: [WebTopButton]
    /// How far down the screen the middle of the buttons is, and how far in from its sides, as the page lays them out.
    public var middle: Double
    public var side: Double
    /// A sheet, a dialog or the menu is open on the page, or it's loading.
    public var hidden: Bool

    public static let none = WebTop(buttons: [], middle: 0, side: 0, hidden: true)

    public init(buttons: [WebTopButton], middle: Double, side: Double, hidden: Bool) {
        self.buttons = buttons
        self.middle = middle
        self.side = side
        self.hidden = hidden
    }

    /// From the page's message, or nil if it isn't one.
    public init?(message: [String: Any]) {
        guard message["type"] as? String == "top", let raw = message["buttons"] as? [Any] else { return nil }
        let buttons: [WebTopButton] = raw.prefix(6).compactMap { item in
            guard let one = item as? [String: Any], let id = one["id"] as? String, !id.isEmpty,
                  let label = one["label"] as? String, !label.isEmpty else { return nil }
            return WebTopButton(id: id, label: label, symbol: one["symbol"] as? String ?? "circle", leading: one["leading"] as? Bool ?? false)
        }
        self.init(buttons: buttons, middle: (message["middle"] as? NSNumber)?.doubleValue ?? 0,
                  side: (message["side"] as? NSNumber)?.doubleValue ?? 0, hidden: message["hidden"] as? Bool ?? false)
    }

    public var leading: [WebTopButton] { buttons.filter(\.leading) }
    public var trailing: [WebTopButton] { buttons.filter { !$0.leading } }
    public var showing: Bool { !hidden && !buttons.isEmpty && middle > 0 }
    /// The same buttons, out of sight, while a page loads.
    public var hiding: WebTop { WebTop(buttons: buttons, middle: middle, side: side, hidden: true) }

    /// Run before the page, so it never shows its own buttons first.
    public static let announce = "window.sirisosApp = Object.assign(window.sirisosApp || {}, { top: true });"

    /// Run in the page when a button is tapped.
    public static func tapScript(_ id: String) -> String {
        "window.sirisosTop && window.sirisosTop(\(WebTabs.jsString(id)));"
    }
}
