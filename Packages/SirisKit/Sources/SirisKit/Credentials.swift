import Foundation

/// What a paired device keeps: the server and its device key (SirisOS 12.21).
public struct Credentials: Codable, Equatable, Sendable {
    public var server: URL
    public var deviceKey: String
    public var deviceID: String
    public var deviceName: String

    public init(server: URL, deviceKey: String, deviceID: String, deviceName: String) {
        self.server = server
        self.deviceKey = deviceKey
        self.deviceID = deviceID
        self.deviceName = deviceName
    }
}

/// Where credentials are kept. The app uses the Keychain; tests use memory.
public protocol CredentialStore: Sendable {
    func load() -> Credentials?
    func save(_ credentials: Credentials) throws
    func clear()
}

public final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private var value: Credentials?
    private let lock = NSLock()

    public init(_ value: Credentials? = nil) { self.value = value }

    public func load() -> Credentials? { lock.withLock { value } }
    public func save(_ credentials: Credentials) throws { lock.withLock { value = credentials } }
    public func clear() { lock.withLock { value = nil } }
}

#if canImport(Security)
import Security

/// The device key in the Keychain, readable only on this device once it's been unlocked.
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    private let service: String
    private let account = "sirisos.device"

    public init(service: String = "com.siris.sirisos") { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func load() -> Credentials? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    public func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    public func clear() { SecItemDelete(query as CFDictionary) }
}
#endif
