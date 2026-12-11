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
    let username: String?
    let server_version: String?  // SirisOS 12.22+
    let app_min_version: String?
}

/// A session for the SirisOS web app shown inside the iPhone app (SirisOS 12.23): the token and the user it signs in.
public struct WebSession: Equatable, Sendable {
    public let token: String
    public let user: String
    /// 0.13.1: when it runs out, so the next launch can open the page straight away while it's still good.
    public let until: Date?

    public init(token: String, user: String, until: Date? = nil) {
        self.token = token
        self.user = user
        self.until = until
    }
}

struct ClaimResponse: Decodable {
    struct Device: Decodable { let id: String; let name: String }
    let device: Device
    let key: String
    let access_token: String
    let expires_in: Int
    let username: String?
    let server_version: String?
    let app_min_version: String?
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
    private var username: String?
    private let now: @Sendable () -> Date
    private let appVersion: String

    /// The versions the server gave at the last sign-in.
    public private(set) var serverInfo: ServerInfo

    public static let decoder = JSONDecoder()
    public static let encoder = JSONEncoder()

    public init(store: CredentialStore, transport: HTTPTransport = URLSessionTransport(), appVersion: String = Compatibility.appVersion,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.transport = transport
        self.appVersion = appVersion
        self.serverInfo = ServerInfo(appVersion: appVersion)
        self.now = now
    }

    /// Sign in now (if needed) and return what the server says about versions.
    public func refreshServerInfo() async throws -> ServerInfo {
        guard let credentials = store.load() else { throw APIError.notPaired }
        token = nil
        _ = try await session(credentials)
        return serverInfo
    }

    /// SirisOS's own check for a newer version on GitHub.
    public func serverUpdates() async throws -> ServerUpdates {
        try await get("/api/v1/updates")
    }

    public var isPaired: Bool { store.load() != nil }
    public var credentials: Credentials? { store.load() }

    /// Pair with a code from SirisOS → Security → iPhone and Watch apps.
    @discardableResult
    public func pair(server typed: String, code: String, name: String, platform: String) async throws -> Credentials {
        let server = try ServerAddress.normalise(typed)
        let body = try Self.encoder.encode(["code": code, "name": name, "platform": platform, "app_version": appVersion])
        let data = try await raw(server, "POST", "/api/v1/devices/claim", body: body, bearer: nil)
        let claim = try Self.decoder.decode(ClaimResponse.self, from: data)
        let credentials = Credentials(server: server, deviceKey: claim.key, deviceID: claim.device.id, deviceName: claim.device.name)
        try store.save(credentials)
        serverInfo = ServerInfo(serverVersion: claim.server_version, appMinVersion: claim.app_min_version, appVersion: appVersion)
        token = (claim.access_token, now().addingTimeInterval(TimeInterval(claim.expires_in - 60)))
        username = claim.username
        return credentials
    }

    /// A session for the web app in the iPhone app. `fresh` gets a new one even if the current one hasn't run out:
    /// the web app asks for that when SirisOS said its session was no good.
    public func webSession(fresh: Bool = false) async throws -> WebSession {
        guard let credentials = store.load() else { throw APIError.notPaired }
        if fresh { token = nil }
        let value = try await session(credentials)
        if username == nil { token = nil; _ = try await session(credentials) }  // the claim's session came from an older server
        return WebSession(token: token?.value ?? value, user: username ?? "", until: token?.until)
    }

    /// Apple Health and Fitness, in Health Auto Export's JSON (SirisOS 12.24), for SirisAI. Big: two minutes to answer.
    public func importHealth(_ export: HealthExport, timeZone: TimeZone = .current) async throws -> HealthImportResult {
        let data = try await request("POST", "/api/v1/health/import/app", body: export.json(timeZone: timeZone), timeout: 120)
        return (try? Self.decoder.decode(HealthImportResult.self, from: data)) ?? HealthImportResult(ok: true, days: nil, ignored: nil)
    }

    /// Forget the pairing on this device (SirisOS still lists it until it's unpaired there).
    public func forget() {
        store.clear()
        token = nil
        username = nil
        serverInfo = ServerInfo(appVersion: appVersion)
    }

    public func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        try Self.decoder.decode(T.self, from: await request("GET", path, body: nil))
    }

    public func post<T: Decodable, B: Encodable>(_ path: String, _ body: B, as type: T.Type = T.self) async throws -> T {
        try Self.decoder.decode(T.self, from: await request("POST", path, body: Self.encoder.encode(body)))
    }

    func request(_ method: String, _ path: String, body: Data?, timeout: TimeInterval = 20,
                 contentType: String = "application/json") async throws -> Data {
        guard let credentials = store.load() else { throw APIError.notPaired }
        do {
            return try await raw(credentials.server, method, path, body: body, bearer: try await session(credentials), timeout: timeout,
                                 contentType: contentType)
        } catch APIError.server(401, _) {
            token = nil
            return try await raw(credentials.server, method, path, body: body, bearer: try await session(credentials), timeout: timeout,
                                 contentType: contentType)
        }
    }

    /// 0.10.0: the recent walks that want photos from Apple Photos (SirisOS 12.31).
    public func walksWantingPhotos() async throws -> PhotoWalks {
        try await get("/api/v1/trails/apple-photos")
    }

    /// 0.10.0: one Apple Photos picture to a walk. The server skips one it already has, or that was removed.
    public func uploadWalkPhoto(_ upload: WalkPhotoUpload) async throws -> UploadedPhoto {
        let form = upload.form()
        let data = try await request("POST", "/api/v1/trails/\(upload.walkID)/photos", body: form.finished(), timeout: 60,
                                     contentType: form.contentType)
        return try Self.decoder.decode(UploadedPhoto.self, from: data)
    }

    private func session(_ credentials: Credentials) async throws -> String {
        if let token, token.until > now() { return token.value }
        let body = try Self.encoder.encode(["key": credentials.deviceKey, "app_version": appVersion])
        do {
            let data = try await raw(credentials.server, "POST", "/api/v1/devices/session", body: body, bearer: nil)
            let fresh = try Self.decoder.decode(SessionToken.self, from: data)
            serverInfo = ServerInfo(serverVersion: fresh.server_version, appMinVersion: fresh.app_min_version, appVersion: appVersion)
            token = (fresh.access_token, now().addingTimeInterval(TimeInterval(fresh.expires_in - 60)))
            if let name = fresh.username { username = name }
            return fresh.access_token
        } catch APIError.server(401, _) {
            throw APIError.unpaired
        }
    }

    private func raw(_ server: URL, _ method: String, _ path: String, body: Data?, bearer: String?,
                     timeout: TimeInterval = 20, contentType: String = "application/json") async throws -> Data {
        guard let url = URL(string: server.absoluteString + path) else { throw APIError.offline("bad address") }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(req)
        } catch let error as APIError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()  // 0.4.1: the screen went away (or loaded twice), not "Can't reach SirisOS"
        } catch is CancellationError {
            throw CancellationError()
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
