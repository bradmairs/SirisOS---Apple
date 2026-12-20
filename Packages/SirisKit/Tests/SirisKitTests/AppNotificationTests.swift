import XCTest
@testable import SirisKit

final class AppNotificationTests: XCTestCase {
    func testCollectsAndPressesButtons() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600,"username":"brad"}"#))
        server.on("/api/v1/push/app/collect", (200, #"""
        {"registered":true,"seq":7,"items":[
          {"seq":6,"title":"Approve the backup","body":"SirisAI asks","url":"/act?t=abc","key":"inbox:1","tag":"inbox:1","urgency":"high",
           "actions":[{"action":"done","title":"Done"},{"action":"later","title":"In an hour"}],"token":"abc"},
          {"seq":7,"title":"Your daily brief is ready","body":"","url":"/brief","key":"brief:2026-12-07","tag":"brief","urgency":"normal"}]}
        """#))
        server.on("/api/v1/push/act", (200, #"{"done":"done","message":"Marked done.","url":"/inbox"}"#))
        let store = MemoryCredentialStore()
        try store.save(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "k", deviceID: "dev_1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server, appVersion: "0.4.0")

        let batch = try await api.collectNotifications(after: 5)
        XCTAssertEqual(server.seen.last?.url?.query, "after=5")
        XCTAssertEqual(batch.items.map(\.seq), [6, 7])
        XCTAssertEqual(batch.items[0].category, "sirisos.done.later")
        XCTAssertNil(batch.items[1].category)
        let said = try await api.pressNotificationAction(token: "abc", action: "done")
        XCTAssertEqual(said, "Marked done.")
        XCTAssertEqual(server.body(server.seen.count - 1)["action"] as? String, "done")
    }

    func testSendsThePushTokenAndSkipsWhatAppleShowed() async throws {
        XCTAssertEqual(PushToken.hex(Data([0x0a, 0xff, 0x01])), "0aff01")
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/push/app", (200, #"{"registered":true,"topics":["inbox"],"seq":3,"instant":true}"#))
        server.on("/api/v1/push/app/collect", (200, #"{"registered":true,"seq":4,"items":[{"seq":4,"title":"Hi","pushed":true}]}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)

        let settings = try await api.registerNotifications(topics: ["inbox"], label: "iPhone", apns: "0aff01", apnsEnv: "production")
        XCTAssertEqual(settings.instant, true)
        XCTAssertEqual(server.body(1)["apns"] as? String, "0aff01")
        XCTAssertEqual(server.body(1)["apns_env"] as? String, "production")

        _ = try await api.registerNotifications(topics: ["inbox"], label: "iPhone")
        XCTAssertNil(server.body(2)["apns"], "no token yet: nothing sent for it")
        XCTAssertNil(server.body(2)["apns_env"])

        let batch = try await api.collectNotifications(after: 3)
        XCTAssertEqual(batch.items.first?.pushed, true)
    }

    func testSendsATestAndSaysHowItWent() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/push/app/test", (200, #"{"registered":true,"sent":false,"instant":false,"detail":"Apple turned down the key."}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let result = try await APIClient(store: store, transport: server).testNotification()
        XCTAssertEqual(result, NotificationTest(sent: false, instant: false, detail: "Apple turned down the key."))
        XCTAssertEqual(server.seen.last?.httpMethod, "POST")
    }
}
