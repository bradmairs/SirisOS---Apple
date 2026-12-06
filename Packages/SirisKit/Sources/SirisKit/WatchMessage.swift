import Foundation

/// What the iPhone and the Watch tell each other over WatchConnectivity, as plain dictionaries.
///
/// The Watch never talks to SirisOS itself: the iPhone sends it today's plan, and the Watch
/// hands back the finished workout, which the iPhone sends on (or keeps in its outbox).
public enum WatchMessage {
    public static let planKey = "gymPlan"
    public static let sessionKey = "gymSession"
    public static let unitKey = "unit"

    public static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }
    public static func decode<T: Decodable>(_ type: T.Type, _ data: Any?) -> T? {
        guard let data = data as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
