import XCTest
@testable import SirisKit

/// Ticking tasks off from the Tasks widget (SirisOS 12.65), and how their days read.
final class TasksTests: XCTestCase {
    private func api(_ server: FakeServer) -> APIClient {
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        return APIClient(store: store, transport: server)
    }

    func testDays() {
        XCTAssertEqual(TaskDay.label("2026-12-24", today: "2026-12-23"), "Tomorrow")
        XCTAssertEqual(TaskDay.label("2026-12-22", today: "2026-12-23"), "Yesterday")
        XCTAssertEqual(TaskDay.label("2027-01-01", today: "2026-12-23"), "Fri 1 Jan")
        XCTAssertEqual(TaskDay.away("2027-01-01", today: "2026-12-31"), 1)
        XCTAssertEqual(TaskDay.label("soon", today: "2026-12-23"), "soon")
    }

    func testSeveralAtOnce() async throws {
        let server = FakeServer()
        server.on("/api/v1/tasks/many", (200, #"{"changed":2,"missing":0,"undo":"batch1"}"#))
        let client = api(server)
        let done = try await client.changeTasks(["sirisos:a", "sirisos:b"], .done)
        XCTAssertEqual(done, TasksChanged(changed: 2, undo: "batch1"))
        let sent = server.body(server.seen.count - 1)
        XCTAssertEqual(sent["ids"] as? [String], ["sirisos:a", "sirisos:b"])
        XCTAssertEqual(sent["action"] as? String, "done")
    }
}
