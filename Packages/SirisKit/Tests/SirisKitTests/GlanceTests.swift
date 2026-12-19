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

/// 0.19.0: the Sleep, Activity, Agenda, Habits and SirisGym widgets (SirisOS 12.50).
final class GlanceChartsTests: XCTestCase {
    private let more = #"""
    {"tasks":{"count":1,"next":null},
     "days":[{"date":"2026-12-13","steps":8000,"sleep_hours":6.5},{"date":"2026-12-14","steps":12000,"sleep_hours":8},
             {"date":"2026-12-15","steps":null,"sleep_hours":null},{"date":"2026-12-16","steps":9100,"sleep_hours":7},
             {"date":"2026-12-17","steps":7000,"sleep_hours":7.5},{"date":"2026-12-18","steps":10400,"sleep_hours":7.4},
             {"date":"2026-12-19","steps":3200,"sleep_hours":null,"exercise_minutes":12,"mindful_minutes":10,"resting_heart_rate":54}],
     "agenda":[{"title":"Design review","start":"2026-12-19T09:30:00+11:00","end":"2026-12-19T10:30:00+11:00","location":"Room 2"},
               {"title":"Gym","start":"2026-12-19T17:30:00+11:00","end":null,"location":null}],
     "habit_list":[{"name":"Stretch","done":true,"streak":12},{"name":"Read","done":false,"streak":0}],
     "gym_week":{"days":[true,false,true,false,false,false,false],"today":5,"per_week":4},"sleep_goal":8}
    """#

    func testTheWeekAndToday() throws {
        let g = try JSONDecoder().decode(Glance.self, from: Data(more.utf8))
        XCTAssertEqual(g.days?.count, 7)
        XCTAssertEqual(g.days?.map(\.initial), ["S", "M", "T", "W", "T", "F", "S"])
        XCTAssertEqual(g.lastNight, 7.4)  // today's night not in yet: yesterday's
        XCTAssertEqual(try XCTUnwrap(g.sleepAverage), 7.28, accuracy: 0.001)
        XCTAssertEqual(g.today?.steps, 3200)
        XCTAssertEqual(g.today?.mindfulMinutes, 10)
        XCTAssertEqual(g.sleepGoal, 8)
        XCTAssertEqual(Glance.hours(7.4), "7h 24m")
        XCTAssertEqual(Glance.hours(8), "8h")
        XCTAssertEqual(Glance.compact(9120), "9.1k")
        XCTAssertEqual(Glance.compact(12000), "12k")
        XCTAssertEqual(Glance.compact(860), "860")
    }

    func testAgendaHabitsAndTheGymWeek() throws {
        let g = try JSONDecoder().decode(Glance.self, from: Data(more.utf8))
        let review = try XCTUnwrap(g.agenda?.first)
        XCTAssertEqual(review.location, "Room 2")
        XCTAssertTrue(review.isOn(at: try XCTUnwrap(WorkTime.date("2026-12-18T22:45:00Z"))))
        XCTAssertFalse(review.isOn(at: try XCTUnwrap(WorkTime.date("2026-12-18T23:45:00Z"))))
        let gym = try XCTUnwrap(g.agenda?.last)
        XCTAssertTrue(gym.isOn(at: try XCTUnwrap(WorkTime.date("2026-12-19T06:45:00Z"))))  // no end: half an hour
        XCTAssertEqual(g.habitList?.map(\.done), [true, false])
        XCTAssertEqual(g.habitList?.first?.streak, 12)
        XCTAssertEqual(g.gymWeek?.trained, 2)
        XCTAssertEqual(g.gymWeek?.line, "2 of 4 this week")
        XCTAssertEqual(Glance.GymWeek(days: [false, true], today: 1).line, "1 this week")
    }
}
