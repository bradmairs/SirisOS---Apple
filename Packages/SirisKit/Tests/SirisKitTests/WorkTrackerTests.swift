import XCTest
@testable import SirisKit

/// 0.14.0: Work's Now tracker (SirisOS 12.38).
final class WorkTrackerTests: XCTestCase {
    private func api(_ server: FakeServer) -> APIClient {
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        return APIClient(store: store, transport: server)
    }

    private let running = #"""
    {"running":{"what":"Melrose East Pump Station","code":"GVW-123","project":"Melrose East Pump Station","started":"2026-12-16T09:05:00+11:00",
     "start":"09:05","elapsed_min":65,"focus":{"minutes":25,"break_min":5,"ends":"2026-12-16T09:30:00+11:00","seconds_left":0,"done":true},"kept":false},
     "paused":null,"today_h":1.58,"recent":[{"what":"Team meeting","code":""},{"what":"pump","code":""}],
     "codewords":[{"word":"pump","code":"GVW-123","project":"Melrose East Pump Station"}],"round_min":0,"at":"2026-12-16T10:10:00+11:00",
     "closed":{"id":"e1","date":"2026-12-16","what":"Team meeting","hours":0.5,"code":"","start":"08:35","end":"09:05","from":"tracker"}}
    """#

    func testSwitchingSendsTheWordsAndReadsWhatsRunning() async throws {
        let server = FakeServer()
        server.on("/api/v1/work/tracker/start", (200, running))
        let state = try await api(server).startTask("pump")
        XCTAssertEqual(server.body(server.seen.count - 1)["text"] as? String, "pump")
        XCTAssertEqual(state.summary, "Team meeting: 0.5 h written down. Now on Melrose East Pump Station, since 09:05. 1.58 h today.")
        let activity = try XCTUnwrap(state.activity)
        XCTAssertEqual(activity.what, "Melrose East Pump Station")
        XCTAssertEqual(activity.detail, "GVW-123")
        XCTAssertEqual(activity.started, WorkTime.date("2026-12-15T22:05:00Z"))
        XCTAssertEqual(activity.focusEnds, WorkTime.date("2026-12-15T22:30:00Z"))
        XCTAssertEqual(state.choices, ["pump", "Team meeting"])
    }

    func testPausedAndIdle() throws {
        let paused = try JSONDecoder().decode(TrackerState.self, from: Data(#"{"running":null,"paused":{"what":"Report","code":"","project":"","since":"2026-12-16T12:30:00+11:00"},"today_h":0,"recent":[],"codewords":[]}"#.utf8))
        XCTAssertNil(paused.activity)
        XCTAssertEqual(paused.summary, "Report is paused.")
        let idle = try JSONDecoder().decode(TrackerState.self, from: Data(#"{"running":null,"paused":null,"today_h":7.5,"recent":[],"codewords":[]}"#.utf8))
        XCTAssertEqual(idle.summary, "Nothing's running. 7.5 h today.")
    }

    func testStopAndPausePostToTheirRoutes() async throws {
        let server = FakeServer()
        let idle = #"{"running":null,"paused":null,"today_h":2,"recent":[],"codewords":[]}"#
        server.on("/api/v1/work/tracker/stop", (200, idle))
        server.on("/api/v1/work/tracker/pause", (200, idle))
        let client = api(server)
        _ = try await client.stopTask()
        _ = try await client.pauseTask()
        XCTAssertEqual(server.seen.suffix(2).map { $0.url?.path }, ["/api/v1/work/tracker/stop", "/api/v1/work/tracker/pause"])
        XCTAssertEqual(server.seen.last?.httpMethod, "POST")
    }

    func testHours() {
        XCTAssertEqual(WorkTime.hours(1.5), "1.5 h")
        XCTAssertEqual(WorkTime.hours(8), "8 h")
    }
}
