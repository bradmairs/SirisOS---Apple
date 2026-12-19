import XCTest
@testable import SirisKit

/// 0.18.0: the Home Screen and Lock Screen widgets' glance (SirisOS 12.49).
final class GlanceTests: XCTestCase {
    private let full = #"""
    {"at":"2026-12-19T07:10+11:00","tasks":{"count":3,"next":"Book the car service"},
     "event":{"title":"Design review","start":"2026-12-19T09:30:00+11:00"},
     "readiness":{"score":78.4,"band":"good"},"gym":{"next":"Push","trained_today":false},"rest":null,
     "habits":{"done":2,"of":5,"left":["Stretch","Read","Walk"]},"renewal":{"name":"Rego","days_left":12},
     "goals":[{"id":"b","title":"Meditate 5 days a week","value":4.2,"target":5,"unit":"days a week","percent":84,
               "state":"behind","per":"week","today_logged":0},
              {"id":"a","title":"Read 12 books","value":9,"target":12,"unit":"","percent":75,"state":"on_track","per":null,
               "today_logged":null}]}
    """#

    func testTheAppSignsInAndReadsTheGlance() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/glance/app", (200, full))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let g = try await APIClient(store: store, transport: server).glance()
        XCTAssertEqual(g.tasksLine, "3 tasks")
        XCTAssertEqual(g.tasks?.next, "Book the car service")
        XCTAssertEqual(g.event?.title, "Design review")
        XCTAssertEqual(g.eventStart, WorkTime.date("2026-12-18T22:30:00Z"))
        XCTAssertEqual(g.readinessLine, "Ready 78")
        XCTAssertEqual(g.gymLine, "Gym: Push")
        XCTAssertEqual(g.habitsLine, "Habits 2/5")
        XCTAssertEqual(g.renewalLine, "Rego in 12 days")
        XCTAssertEqual(g.goals?.map(\.id), ["b", "a"])
        let top = try XCTUnwrap(g.topGoal)
        XCTAssertEqual(top.figure, "4.2 of 5 days a week")
        XCTAssertTrue(top.isBehind)
        XCTAssertEqual(top.fraction, 0.84, accuracy: 0.001)
        XCTAssertEqual(top.todayLogged, 0)
        XCTAssertEqual(g.goals?[1].figure, "9 of 12")
    }

    func testAnOlderServerOrAMissingPartLeavesItOut() throws {
        let g = try JSONDecoder().decode(Glance.self, from: Data(#"{"at":"2026-12-19T07:10+11:00","tasks":{"count":0,"next":null},"event":null,"readiness":null,"gym":null,"habits":null,"renewal":null}"#.utf8))
        XCTAssertEqual(g.tasksLine, "No tasks")
        XCTAssertNil(g.goals)
        XCTAssertNil(g.topGoal)
        XCTAssertNil(g.eventStart)
        XCTAssertNil(g.habitsLine)
        XCTAssertNil(g.readinessLine)
    }

    func testNumbersAndTimes() {
        XCTAssertEqual(Glance.number(5), "5")
        XCTAssertEqual(Glance.number(4.24), "4.2")
        XCTAssertEqual(Glance.number(1000), "1,000")
        let melbourne = TimeZone(identifier: "Australia/Melbourne")!
        XCTAssertEqual(Glance.date("2026-12-19T09:30", timeZone: melbourne), WorkTime.date("2026-12-18T22:30:00Z"))
        XCTAssertEqual(Glance.date("2026-12-19T09:30:00", timeZone: melbourne), WorkTime.date("2026-12-18T22:30:00Z"))
        XCTAssertNil(Glance.date("soon"))
        XCTAssertEqual(Glance(renewal: .init(name: "Rego", daysLeft: 1)).renewalLine, "Rego tomorrow")
        XCTAssertEqual(Glance(gym: .init(next: "Legs", trainedToday: true)).gymLine, "Trained today")
    }
}

final class AppLinkTests: XCTestCase {
    func testAWidgetsLinkOpensOnlySirisOSsOwnPages() {
        XCTAssertEqual(AppLink.url("/tasks").absoluteString, "sirisos://open?path=/tasks")
        XCTAssertEqual(AppLink.path(from: AppLink.url("/year?goals=2027")), "/year?goals=2027")
        XCTAssertEqual(AppLink.path(from: URL(string: "sirisos://open")!), "/")
        XCTAssertNil(AppLink.path(from: URL(string: "sirisos://open?path=//evil.example")!))
        XCTAssertNil(AppLink.path(from: URL(string: "sirisos://open?path=https://evil.example")!))
        XCTAssertNil(AppLink.path(from: URL(string: "https://open?path=/tasks")!))
    }
}
