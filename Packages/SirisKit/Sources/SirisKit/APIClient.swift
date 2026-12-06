import Foundation

/// Something the server said no to, in its own words where it gave them.
public enum APIError: Error, Equatable, LocalizedError {
    case notPaired
    case unpaired
    case server(status: Int, detail: String)
    case offline(String)

    public var errorDescription: String? {
        switch self {
        case .notPaired: return "This device isn't paired with SirisOS yet."
        case .unpaired: return "This device was unpaired in SirisOS. Pair it again."
        case let .server(status, detail): return detail.isEmpty ? "SirisOS answered \(status)." : detail
        case let .offline(why): return "Can't reach SirisOS: \(why)"
        }
    }
}

/// Sends requests to SirisOS. URLSession by default; tests give their own.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.offline("no HTTP response") }
        return (data, http)
    }
}

struct SessionToken: Decodable {
    let access_token: String
    let expires_in: Int
}

struct ClaimResponse: Decodable {
    struct Device: Decodable { let id: String; let name: String }
    let device: Device
    let key: String
    let access_token: String
    let expires_in: Int
}

/// The SirisOS API for a paired device.
///
/// Pairing swaps a code from SirisOS → Security for this device's own key. After that the
/// key is traded for a one-hour session whenever one is needed, and a request that comes back
/// 401 gets one fresh session and one more try.
public actor APIClient {
    private let store: CredentialStore
    private let transport: HTTPTransport
    private var token: (value: String, until: Date)?
    private let now: @Sendable () -> Date

    public static let decoder = JSONDecoder()
    public static let encoder = JSONEncoder()

    public init(store: CredentialStore, transport: HTTPTransport = URLSessionTransport(), now: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.transport = transport
        self.now = now
    }

    public var isPaired: Bool { store.load() != nil }
    public var credentials: Credentials? { store.load() }

    /// Pair with a code from SirisOS → Security → iPhone and Watch apps.
    @discardableResult
    public func pair(server typed: String, code: String, name: String, platform: String) async throws -> Credentials {
        let server = try ServerAddress.normalise(typed)
        let body = try Self.encoder.encode(["code": code, "name": name, "platform": platform])
        let data = try await raw(server, "POST", "/api/v1/devices/claim", body: body, bearer: nil)
        let claim = try Self.decoder.decode(ClaimResponse.self, from: data)
        let credentials = Credentials(server: server, deviceKey: claim.key, deviceID: claim.device.id, deviceName: claim.device.name)
        try store.save(credentials)
        token = (claim.access_token, now().addingTimeInterval(TimeInterval(claim.expires_in - 60)))
        return credentials
    }

    /// Forget the pairing on this device (SirisOS still lists it until it's unpaired there).
    public func forget() {
        store.clear()
        token = nil
    }

    public func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        try Self.decoder.decode(T.self, from: await request("GET", path, body: nil))
    }

    public func post<T: Decodable, B: Encodable>(_ path: String, _ body: B, as type: T.Type = T.self) async throws -> T {
        try Self.decoder.decode(T.self, from: await request("POST", path, body: Self.encoder.encode(body)))
    }

    func request(_ method: String, _ path: String, body: Data?) async throws -> Data {
        guard let credentials = store.load() else { throw APIError.notPaired }
        do {
            return try await raw(credentials.server, method, path, body: body, bearer: try await session(credentials))
        } catch APIError.server(401, _) {
            token = nil
            return try await raw(credentials.server, method, path, body: body, bearer: try await session(credentials))
        }
    }

    private func session(_ credentials: Credentials) async throws -> String {
        if let token, token.until > now() { return token.value }
        let body = try Self.encoder.encode(["key": credentials.deviceKey])
        do {
            let data = try await raw(credentials.server, "POST", "/api/v1/devices/session", body: body, bearer: nil)
            let fresh = try Self.decoder.decode(SessionToken.self, from: data)
            token = (fresh.access_token, now().addingTimeInterval(TimeInterval(fresh.expires_in - 60)))
            return fresh.access_token
        } catch APIError.server(401, _) {
            throw APIError.unpaired
        }
    }

    private func raw(_ server: URL, _ method: String, _ path: String, body: Data?, bearer: String?) async throws -> Data {
        guard let url = URL(string: server.absoluteString + path) else { throw APIError.offline("bad address") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(req)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.offline(error.localizedDescription)
        }
        guard (200..<300).contains(response.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String ?? ""
            throw APIError.server(status: response.statusCode, detail: detail)
        }
        return data
    }
}
