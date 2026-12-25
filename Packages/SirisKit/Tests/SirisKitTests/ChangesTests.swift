import XCTest
@testable import SirisKit

/// 0.26.0: shake to undo (SirisOS 12.64's changes).
final class ChangesTests: XCTestCase {
    private let log = #"""
    {"saves":[
      {"id":"b3","at":"2026-12-25T01:00:00.123456+00:00","area":"Tasks","url":"/tasks","who":"your phone","total":1,"undoable":false,"changes":[{"id":"c3","action":"added","label":"Milk","detail":[],"undone":true}]},
      {"id":"b2","at":"2026-12-25T00:55:00+00:00","area":"Tasks","url":"/tasks","who":"you","total":1,"undoable":true,"changes":[{"id":"c2","action":"changed","label":"Call the vet","detail":["due: 2026-12-21 → 2026-12-28"],"undone":false}]},
      {"id":"b1","at":"2026-12-24T00:55:00+00:00","area":"Meals","url":"/meals","who":"you","total":3,"undoable":true,"changes":[]}],
     "more":null,"areas":["Meals","Tasks"],"keep_days":30}
    """#

    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testTheNewestNotUndoneSaysWhatItIs() throws {
        let read = try JSONDecoder().decode(ChangeLog.self, from: Data(log.utf8))
        XCTAssertEqual(read.newest?.id, "b2")
        XCTAssertEqual(read.newest?.question(now: at("2026-12-25T01:00:30Z")), "Tasks: “Call the vet” changed, 5 minutes ago.\ndue: 2026-12-21 → 2026-12-28")
        XCTAssertEqual(read.saves[2].question(now: at("2026-12-25T01:00:30Z")), "Meals: 3 changes, a day ago")
        XCTAssertEqual(read.saves[0].question(now: at("2026-12-25T01:00:30Z")), "Tasks: “Milk” added, just now")
        XCTAssertNil(ChangeLog.Save.ago("soon", now: Date()))
    }

    func testAsksForYoursAndUndoesOne() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/changes", (200, log))
        server.on("/api/v1/changes/b2/undo", (200, #"{"undone":1,"text":"Tasks: Call the vet is back as it was"}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        let newest = try await api.newestChange()
        XCTAssertEqual(newest?.id, "b2")
        XCTAssertEqual(server.seen.last?.url?.query, "by=me&limit=10")
        let said = try await api.undoNewest("b2")
        XCTAssertEqual(said, "Tasks: Call the vet is back as it was")
        XCTAssertEqual(server.seen.last?.httpMethod, "POST")
    }
}
