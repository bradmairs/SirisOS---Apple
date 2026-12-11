import XCTest
@testable import SirisKit

/// A pretend SirisOS: answers each path with a status and body, and records what was asked.
final class FakeServer: HTTPTransport, @unchecked Sendable {
    var routes: [String: [(Int, String)]] = [:]
    var seen: [URLRequest] = []
    private let lock = NSLock()

    func on(_ path: String, _ answers: (Int, String)...) { routes[path] = answers }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try lock.withLock {
            seen.append(request)
            let path = request.url!.path
            guard var queue = routes[path], !queue.isEmpty else { throw URLError(.cannotConnectToHost) }
            let answer = queue.count > 1 ? queue.removeFirst() : queue[0]
            routes[path] = queue
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.0, httpVersion: nil, headerFields: nil)!
            return (Data(answer.1.utf8), response)
        }
    }

    func body(_ i: Int) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: seen[i].httpBody ?? Data()) as? [String: Any]) ?? [:]
    }
}

final class APIClientTests: XCTestCase {
    let claimed = #"{"device":{"id":"d1","name":"iPhone"},"key":"sdk_abc","access_token":"t1","expires_in":3600,"username":"brad","server_version":"12.26.0","app_min_version":"0.1.0"}"#

    func testPairsAndUsesTheSession() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/claim", (200, claimed))
        server.on("/api/v1/auth/me", (200, #"{"username":"brad"}"#))
        let store = MemoryCredentialStore()
        let api = APIClient(store: store, transport: server, appVersion: "0.1.0")

        let creds = try await api.pair(server: "sirisos.home", code: "abcd-efgh", name: "iPhone", platform: "ios")
        XCTAssertEqual(creds.server.absoluteString, "https://sirisos.home")
        XCTAssertEqual(store.load()?.deviceKey, "sdk_abc")
        XCTAssertEqual(server.body(0)["code"] as? String, "abcd-efgh")
        XCTAssertEqual(server.body(0)["app_version"] as? String, "0.1.0", "the server learns the app's version")
        let info = await api.serverInfo
        XCTAssertEqual(info.serverVersion, "12.26.0")
        XCTAssertEqual(info.verdict, .fine)

        let me: [String: String] = try await api.get("/api/v1/auth/me")
        XCTAssertEqual(me["username"], "brad")
        XCTAssertEqual(server.seen.last?.value(forHTTPHeaderField: "Authorization"), "Bearer t1", "the claim's session is used, no extra call")
    }

    func testAnExpiredSessionIsRenewedOnce() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t2","expires_in":3600}"#))
        server.on("/api/v1/auth/me", (401, #"{"detail":"Invalid or expired session."}"#), (200, #"{"username":"brad"}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)

        let me: [String: String] = try await api.get("/api/v1/auth/me")
        XCTAssertEqual(me["username"], "brad")
        XCTAssertEqual(server.seen.map { $0.url!.path }, ["/api/v1/devices/session", "/api/v1/auth/me", "/api/v1/devices/session", "/api/v1/auth/me"])
    }

    func testAnUnpairedDeviceIsTold() async {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (401, #"{"detail":"This device isn't paired with SirisOS any more. Pair it again."}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_gone", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        do {
            let _: [String: String] = try await api.get("/api/v1/gym")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? APIError, .unpaired)
        }
    }

    func testAWrongCodeShowsTheServersWords() async {
        let server = FakeServer()
        server.on("/api/v1/devices/claim", (401, #"{"detail":"That code isn't right or has run out."}"#))
        let api = APIClient(store: MemoryCredentialStore(), transport: server)
        do {
            try await api.pair(server: "sirisos.home", code: "nope-nope", name: "iPhone", platform: "ios")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error.localizedDescription, "That code isn't right or has run out.")
        }
    }

    func testTheOutboxKeepsWhatFailedToSend() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let outbox = Outbox(file: file)
        let a = GymSession(id: "a", title: "A", started_at: "2026-12-06T08:00:00Z", ended_at: nil, routine_id: nil, day: nil, gym: nil, entries: [])
        var b = a
        b.id = "b"
        await outbox.add(a)
        await outbox.add(b)
        await outbox.add(a)  // sent again: replaced, not doubled
        let sent = await outbox.flush { session in
            if session.id == "a" { throw URLError(.notConnectedToInternet) }
        }
        XCTAssertEqual(sent, 0)
        let reopened = Outbox(file: file)
        let waiting = await reopened.pending.map(\.id)
        XCTAssertEqual(waiting, ["a", "b"], "a resend replaces in place, oldest first")
        let all = await reopened.flush { _ in }
        XCTAssertEqual(all, 2)
    }
}

/// SirisOS 12.23: the web app inside the iPhone app signs in with the device's session.
final class WebSessionTests: XCTestCase {
    let creds = Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone")

    func testGivesTheSessionAndItsUser() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600,"username":"brad"}"#))
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let api = APIClient(store: MemoryCredentialStore(creds), transport: server, now: { start })
        let web = try await api.webSession()
        XCTAssertEqual(web, WebSession(token: "t1", user: "brad", until: start.addingTimeInterval(3600 - 60)))
        _ = try await api.webSession()
        XCTAssertEqual(server.seen.count, 1, "a session that hasn't run out is reused")
    }

    func testFreshAsksAgain() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600,"username":"brad"}"#),
                  (200, #"{"access_token":"t2","expires_in":3600,"username":"brad"}"#))
        let api = APIClient(store: MemoryCredentialStore(creds), transport: server)
        _ = try await api.webSession()
        let web = try await api.webSession(fresh: true)
        XCTAssertEqual(web.token, "t2")
    }

    func testAnUnpairedDeviceGetsNone() async {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (401, #"{"detail":"This device isn't paired with SirisOS any more."}"#))
        let api = APIClient(store: MemoryCredentialStore(creds), transport: server)
        do {
            _ = try await api.webSession(fresh: true)
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? APIError, .unpaired)
        }
    }
}


/// A request the system cancelled (a SwiftUI task restarting): not "Can't reach SirisOS" (0.4.1).
final class CancelledTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.cancelled) }
}

final class CancelledTests: XCTestCase {
    func testACancelledRequestIsACancellationNotAnOfflineError() async throws {
        let store = MemoryCredentialStore()
        try store.save(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "k", deviceID: "d", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: CancelledTransport(), appVersion: "0.4.1")
        do {
            _ = try await api.serverUpdates()
            XCTFail("should throw")
        } catch is CancellationError {
        } catch {
            XCTFail("got \(error)")
        }
    }
}

/// 0.13.1: the page opens at once on a session that's still good from last time.
final class PageSessionTests: XCTestCase {
    let server = URL(string: "https://sirisos.home")!
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testUsableWithTimeToSpareOnTheSameServer() {
        XCTAssertTrue(PageSession(server: server, until: now.addingTimeInterval(30 * 60)).usable(for: server, now: now))
        XCTAssertFalse(PageSession(server: server, until: now.addingTimeInterval(60)).usable(for: server, now: now), "about to run out")
        XCTAssertFalse(PageSession(server: server, until: now.addingTimeInterval(-60)).usable(for: server, now: now), "run out")
        XCTAssertFalse(PageSession(server: URL(string: "https://other.home")!, until: now.addingTimeInterval(1800)).usable(for: server, now: now),
                       "paired with another server since")
    }

    func testKeptBetweenLaunches() {
        let defaults = UserDefaults(suiteName: "PageSessionTests")!
        defaults.removePersistentDomain(forName: "PageSessionTests")
        XCTAssertNil(PageSession.load(from: defaults))
        let kept = PageSession(server: server, until: now)
        kept.save(to: defaults)
        XCTAssertEqual(PageSession.load(from: defaults), kept)
        PageSession.forget(in: defaults)
        XCTAssertNil(PageSession.load(from: defaults))
    }
}
