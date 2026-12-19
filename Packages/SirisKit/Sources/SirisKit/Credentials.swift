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
///
/// 0.18.0: kept in a Keychain group the app shares with its widgets (`SirisKeychainGroup` in each Info.plist), so the
/// Home Screen widgets sign in as this device too. A key saved before 0.18.0 is moved into the group the first time
/// it's read. If the group can't be used, it stays where it was and the app works as before (only the widgets can't
/// sign in).
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    private let service: String
    private let account = "sirisos.device"
    private let group: String?

    public init(service: String = "com.siris.sirisos", group: String? = KeychainCredentialStore.sharedGroup) {
        self.service = service
        self.group = group
    }

    /// The shared group from the Info.plist, once Xcode has filled in the team ("8AG….com.bradmairs.sirisos.shared").
    public static var sharedGroup: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SirisKeychainGroup") as? String,
              !value.isEmpty, !value.contains("$("), !value.hasPrefix(".") else { return nil }
        return value
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func copy(_ q: [String: Any]) -> Credentials? {
        var q = q
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    public func load() -> Credentials? {
        guard let group else { return copy(query) }
        var shared = query
        shared[kSecAttrAccessGroup as String] = group
        if let found = copy(shared) { return found }
        // Saved before 0.18.0, in the app's own group: move it into the shared one, so the widgets can read it.
        guard let old = copy(query) else { return nil }
        _ = SecItemUpdate(query as CFDictionary, [kSecAttrAccessGroup as String: group] as CFDictionary)
        return old
    }

    public func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        SecItemDelete(query as CFDictionary)  // every copy, in any group
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if let group {
            var shared = q
            shared[kSecAttrAccessGroup as String] = group
            if SecItemAdd(shared as CFDictionary, nil) == errSecSuccess { return }
        }
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    public func clear() { SecItemDelete(query as CFDictionary) }
}
#endif
