import XCTest
@testable import SirisKit

/// 0.21.0: the app's own Tasks screen (SirisOS 12.65).
final class TasksTests: XCTestCase {
    private let list = #"""
    {"date":"2026-12-23","groups":{
      "overdue":[{"id":"sirisos:a","source":"sirisos","title":"Call the vet","detail":null,"due":"2026-12-21","time":null,"repeat":"none","every_days":null,"group":"overdue","area":"personal","area_set":false}],
      "today":[{"id":"sirisos:b","title":"Bins out","detail":"Recycling","due":"2026-12-23","time":"19:00","repeat":"weekly","every_days":null,"area":"personal"}],
      "week":[],
      "later":[{"id":"sirisos:c","title":"Haircut","due":"2027-01-08","repeat":"every","every_days":49}],
      "someday":[]},
     "counts":{"overdue":1,"today":1,"week":0,"later":1,"someday":0},"hidden_work":2,"weekend":false}
    """#

    private func api(_ server: FakeServer) -> APIClient {
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        return APIClient(store: store, transport: server)
    }

    private func board() throws -> TaskBoard { try JSONDecoder().decode(TaskBoard.self, from: Data(list.utf8)) }

    func testReadsTheList() throws {
        let b = try board()
        XCTAssertEqual(b.parts.map(\.group), [.overdue, .today, .later])  // the empty ones don't show
        XCTAssertEqual(b.count, 3)
        XCTAssertEqual(b.hiddenWork, 2)
        XCTAssertEqual(b.parts[0].items[0].line(today: b.date), "2 days ago")
        XCTAssertEqual(b.parts[1].items[0].line(today: b.date), "19:00 · Every week")
        XCTAssertEqual(b.parts[2].items[0].line(today: b.date), "Fri 8 Jan · Every 49 days")
    }

    func testTickedOnesGoAtOnce() throws {
        let b = try board().without(["sirisos:a", "sirisos:c"])
        XCTAssertEqual(b.parts.map(\.group), [.today])
    }

    func testDays() {
        XCTAssertEqual(TaskDay.label("2026-12-24", today: "2026-12-23"), "Tomorrow")
        XCTAssertEqual(TaskDay.label("2026-12-22", today: "2026-12-23"), "Yesterday")
        XCTAssertEqual(TaskDay.label("2027-01-01", today: "2026-12-23"), "Fri 1 Jan")
        XCTAssertEqual(TaskDay.away("2027-01-01", today: "2026-12-31"), 1)
        XCTAssertEqual(TaskDay.label("soon", today: "2026-12-23"), "soon")
    }

    func testSeveralAtOnceThenUndo() async throws {
        let server = FakeServer()
        server.on("/api/v1/tasks/many", (200, #"{"changed":2,"missing":0,"undo":"batch1"}"#))
        server.on("/api/v1/changes/batch1/undo", (200, #"{"undone":1}"#))
        let client = api(server)
        let done = try await client.changeTasks(["sirisos:a", "sirisos:b"], .done)
        XCTAssertEqual(done, TasksChanged(changed: 2, undo: "batch1"))
        let sent = server.body(server.seen.count - 1)
        XCTAssertEqual(sent["ids"] as? [String], ["sirisos:a", "sirisos:b"])
        XCTAssertEqual(sent["action"] as? String, "done")
        try await client.undoChange("batch1")
        XCTAssertEqual(server.seen.last?.url?.path, "/api/v1/changes/batch1/undo")
        XCTAssertEqual(server.seen.last?.httpMethod, "POST")
    }

    func testSaysWhatHappened() {
        XCTAssertEqual(TaskAction.done.said(1, title: "Call the vet"), "“Call the vet” done")
        XCTAssertEqual(TaskAction.move.said(3, title: "Call the vet"), "3 tasks moved")
    }

    func testTakingTheDateOffSendsNull() throws {
        var edit = TaskEdit(TaskItem(id: "sirisos:a", title: " Call the vet ", due: "2026-12-21", time: "09:00"))
        edit.due = nil
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(edit)) as? [String: Any]
        XCTAssertTrue(sent?["due"] is NSNull)
        XCTAssertTrue(sent?["time"] is NSNull)  // no time without a day
        XCTAssertEqual(sent?["title"] as? String, "Call the vet")
        XCTAssertNil(sent?["area"])  // only when it was picked, so SirisOS keeps guessing until then
    }

    func testWhatCantBeSaved() {
        XCTAssertEqual(TaskEdit(title: "  ", due: nil, time: nil, notes: "", repeats: "none").problem, "Give the task a title.")
        XCTAssertEqual(TaskEdit(title: "Bins", due: nil, time: nil, notes: "", repeats: "weekly").problem, "A task that repeats needs a date.")
        XCTAssertNil(TaskEdit(title: "Bins", due: "2026-12-23", time: nil, notes: "", repeats: "weekly").problem)
    }

    func testEditsOne() async throws {
        let server = FakeServer()
        server.on("/api/v1/tasks/sirisos:a", (200, "{}"))
        try await api(server).editTask("sirisos:a", TaskEdit(title: "Vet", due: "2026-12-24", time: nil, notes: "", repeats: "none", area: "work"))
        XCTAssertEqual(server.seen.last?.httpMethod, "PATCH")
        XCTAssertEqual(server.body(server.seen.count - 1)["area"] as? String, "work")
    }

    func testTheAppsScreenIsForTheTasksPageOnly() {
        let tabs = [["to": "/", "label": "Home"], ["to": "/tasks", "label": "Tasks"]]
        func page(_ path: String?, active: Int) -> WebTabs {
            var m: [String: Any] = ["type": "tabs", "tabs": tabs, "active": active, "hidden": false]
            if let path { m["path"] = path }
            return WebTabs(message: m)!
        }
        XCTAssertTrue(page("/tasks", active: 1).onTasks)
        XCTAssertTrue(page("/tasks", active: -1).onTasks)  // from the menu, with no tab for it
        XCTAssertFalse(page("/tasks?open=a", active: 1).onTasks)
        XCTAssertFalse(page("/", active: 0).onTasks)
        XCTAssertTrue(page(nil, active: 1).onTasks)  // an older SirisOS doesn't say the page
        XCTAssertFalse(page(nil, active: 0).onTasks)
        XCTAssertTrue(page("/tasks", active: 1).hiding.onTasks)
        XCTAssertFalse(page("/tasks", active: 1).signedOut.onTasks)
        XCTAssertTrue(page("/", active: 0).choosing("/tasks").onTasks)
    }
}
