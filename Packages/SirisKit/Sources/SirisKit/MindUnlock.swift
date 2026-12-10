import Foundation

/// SirisOS's unlock for Clarity and the journal (0.7.0, SirisOS 12.29): the same five-minute token the passkey gives,
/// asked for by this paired iPhone after its own Face ID check.
public struct MindUnlock: Decodable, Equatable, Sendable {
    public let token: String
    public let seconds: Int
}

extension APIClient {
    public func mindUnlock() async throws -> MindUnlock {
        try Self.decoder.decode(MindUnlock.self, from: await request("POST", "/api/v1/mind/unlock/device", body: nil))
    }
}
