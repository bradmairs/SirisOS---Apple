import XCTest
@testable import SirisKit

/// Apple Reminders as the task list (0.28.0, SirisOS 12.91): what goes to and from SirisOS, repeats, days and marks.
final class RemindersTests: XCTestCase {
    private var melbourne: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return c
    }

    func testARoundWithSirisOS() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/tasks/reminders/sync", (200, #"""
        {"connected":true,"waiting":4,"tasks":9,"held":0,"ops":[
          {"kind":"create","task":"aaa111","title":"Pay rego","notes":"","due":"2026-12-30","time":"09:00","repeat":"none","every_days":null},
          {"kind":"change","task":"bbb222","id":"R1","ext":null,"due":null,"time":null},
          {"kind":"complete","task":"ccc333","id":"R2","ext":"x","end":true},
          {"kind":"delete","task":"ddd444","id":"R3","ext":"y"}]}
        """#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        var snapshot = RemindersSnapshot(lists: [RemindersList(id: "L", name: "Groceries", isDefault: true)],
                                         reminders: [RemindersItem(id: "R9", ext: "x9", list: "L", title: "Milk", done: true, doneAt: Date(timeIntervalSince1970: 0))])
        snapshot.connect = true
        let reply = try await api.syncReminders(snapshot)

        let sent = server.body(server.seen.count - 1)
        XCTAssertEqual(sent["connect"] as? Bool, true)
        let list = try XCTUnwrap((sent["lists"] as? [[String: Any]])?.first)
        XCTAssertEqual(list["default"] as? Bool, true)
        let milk = try XCTUnwrap((sent["reminders"] as? [[String: Any]])?.first)
        XCTAssertEqual(milk["repeat"] as? String, "none")
        XCTAssertEqual(milk["done_at"] as? String, "1970-01-01T00:00:00Z")

        XCTAssertEqual(reply.ops.map(\.kind), ["create", "change", "complete", "delete"])
        XCTAssertEqual(reply.ops[0].due, .set("2026-12-30"))
        XCTAssertEqual(reply.ops[1].due, .clear, "null clears it")
        XCTAssertEqual(reply.ops[1].notes, .leave, "not there: as it is")
        XCTAssertNil(reply.ops[1].title)
        XCTAssertTrue(reply.ops[2].end)
        XCTAssertFalse(reply.ops[3].end)
        XCTAssertFalse(RemindersResult(reply.ops[3], error: "No").ok)
    }

    func testRepeatsBothWays() {
        for name in ["daily", "weekdays", "weekly", "fortnightly", "monthly"] {
            XCTAssertEqual(ReminderRepeat.rule(name, everyDays: nil)?.named(dueWeekday: 3), .init(name: name))
        }
        XCTAssertEqual(ReminderRepeat.rule("every", everyDays: 49)?.named(dueWeekday: 3), .init(name: "every", everyDays: 49))
        XCTAssertNil(ReminderRepeat.rule("none", everyDays: nil))
        XCTAssertEqual(ReminderRepeat(.weekly, weekdays: [3]).named(dueWeekday: 3), .init(name: "weekly"))
        XCTAssertEqual(ReminderRepeat(.weekly, every: 3).named(dueWeekday: nil), .init(name: "every", everyDays: 21))
        // Ones SirisOS has no name for stay Reminders' own.
        XCTAssertEqual(ReminderRepeat(.weekly, weekdays: [4, 2]).named(dueWeekday: 2), .init(name: "custom", words: "Every week on Mon, Wed"))
        XCTAssertEqual(ReminderRepeat(.monthly, every: 3).named(dueWeekday: 2), .init(name: "custom", words: "Every 3 months"))
        XCTAssertEqual(ReminderRepeat(.yearly).named(dueWeekday: 2), .init(name: "custom", words: "Every year"))
        XCTAssertEqual(ReminderRepeat(.daily, more: true).named(dueWeekday: 2), .init(name: "custom", words: "Every day"))
        XCTAssertEqual(ReminderRepeat(.other).named(dueWeekday: 2), .init(name: "custom", words: "Repeats"))
    }

    func testDays() throws {
        let at = try XCTUnwrap(ReminderDay.parts(due: "2026-12-30", time: "09:05", calendar: melbourne))
        XCTAssertEqual(at.hour, 9)
        let back = ReminderDay.read(at, calendar: melbourne)
        XCTAssertEqual(back.due, "2026-12-30")
        XCTAssertEqual(back.time, "09:05")
        let allDay = try XCTUnwrap(ReminderDay.parts(due: "2026-12-30", time: nil, calendar: melbourne))
        XCTAssertNil(allDay.hour)
        XCTAssertNil(ReminderDay.read(allDay, calendar: melbourne).time)
        XCTAssertNil(ReminderDay.read(nil).due)
        XCTAssertNil(ReminderDay.parts(due: "soon", time: nil))
        // Set in Perth, three hours behind Melbourne in summer: tomorrow here.
        let perth = DateComponents(timeZone: TimeZone(identifier: "Australia/Perth"), year: 2026, month: 12, day: 30, hour: 22, minute: 30)
        let here = ReminderDay.read(perth, calendar: melbourne)
        XCTAssertEqual(here.due, "2026-12-31")
        XCTAssertEqual(here.time, "01:30")
    }

    func testMarks() {
        XCTAssertEqual(ReminderMark.task(ReminderMark.url("a1b2c3d4e5f6")), "a1b2c3d4e5f6")
        XCTAssertEqual(AppLink.path(from: ReminderMark.url("a1b2")), "/tasks?task=a1b2", "tapping it opens Tasks")
        XCTAssertNil(ReminderMark.task(URL(string: "https://example.com/tasks?task=a1")))
        XCTAssertNil(ReminderMark.task(AppLink.url("/tasks")))
        XCTAssertNil(ReminderMark.task(nil))
    }
}
