import Foundation

/// How the Home Screen widgets look (0.25.0), chosen in the app's Settings. The same two as SETSTRA's.
public enum WidgetStyle: String, CaseIterable, Sendable, Identifiable {
    case glass, bold

    public static let standard: WidgetStyle = .glass

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .glass: return "Blue glass"
        case .bold: return "Bold black"
        }
    }

    /// What was kept, or the standard one if nothing was, or it's from a later version.
    public init(stored: String?) { self = stored.flatMap(WidgetStyle.init(rawValue:)) ?? .standard }
}

/// A bar cut into pieces (Bold black): how many are filled.
public enum SegmentBar {
    /// Something started always shows one piece, and it's only full when it's done.
    public static func filled(_ fraction: Double, of pieces: Int) -> Int {
        guard pieces > 0, fraction > 0 else { return 0 }
        if fraction >= 1 { return pieces }
        return min(max(1, Int((fraction * Double(pieces)).rounded())), max(1, pieces - 1))
    }
}

#if canImport(Security)
import Security

/// Kept in the Keychain group the app already shares with its widgets, as they have no other storage in common. It's no
/// secret, and it's apart from the device key: neither can touch the other.
public enum WidgetStyleStore {
    private static var query: [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "com.siris.sirisos.widgets",
                                kSecAttrAccount as String: "style"]
        if let group = KeychainCredentialStore.sharedGroup { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    public static func load() -> WidgetStyle {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return .standard }
        return WidgetStyle(stored: String(data: data, encoding: .utf8))
    }

    @discardableResult public static func save(_ style: WidgetStyle) -> Bool {
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = Data(style.rawValue.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
#endif
