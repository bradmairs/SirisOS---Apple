import Foundation

/// The address of a SirisOS server, as typed on first launch.
///
/// "sirisos.home", "https://sirisos.home/" and "sirisos.home:8094/" all become a base URL
/// with no trailing slash. Plain http is kept only when it's typed, for a server on the home network.
public enum ServerAddress {
    public enum Problem: Error, Equatable, LocalizedError {
        case empty
        case invalid

        public var errorDescription: String? {
            switch self {
            case .empty: return "Enter your SirisOS server's address."
            case .invalid: return "That doesn't look like a server address."
            }
        }
    }

    public static func normalise(_ typed: String) throws -> URL {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Problem.empty }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard var parts = URLComponents(string: text), let host = parts.host, !host.isEmpty, !host.contains(" ") else {
            throw Problem.invalid
        }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = host.lowercased()
        parts.query = nil
        parts.fragment = nil
        guard let url = parts.url else { throw Problem.invalid }
        return url
    }
}
