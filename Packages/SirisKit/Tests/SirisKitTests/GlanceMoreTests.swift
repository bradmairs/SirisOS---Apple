import XCTest
@testable import SirisKit

/// 0.25.0: the Tasks, Energy, Plants, Bin night and How rested widgets.
final class GlanceMoreTests: XCTestCase {
    private let today = "2026-12-25"
    private let json = #"""
    {"at":"2026-12-25T07:10+11:00","tasks":{"count":2,"next":"Pay rego"},
     "task_list":[{"id":"sirisos:a","title":"Pay rego","due":"2026-12-23","time":null,"group":"overdue"},
                  {"id":"sirisos:b","title":"Post the parcel","due":"2026-12-25","time":"09:00","group":"today"},
                  {"id":"sirisos:c","title":"Book the dentist","due":"2026-12-26","time":null,"group":"week"}],
     "energy":{"now":58,"start":80,"band":"Steady","summary":"Enough for your planned workout.",
               "timeline":[{"time":"06:40","value":80},{"time":"12:00","value":58}]},
     "plants":{"of":4,"due":[{"id":"fern","name":"Fern","late":2},{"id":"basil","name":"Basil","late":0}],"next":{"name":"Cactus","days":6}},
     "bins":{"date":"2026-12-26","days":1,"kinds":["rubbish","recycling"],"text":"Rubbish and recycling"},
     "days":[{"date":"2026-12-24","rested":4},{"date":"2026-12-25","rested":null}]}
    """#
    private func glance() throws -> Glance { try JSONDecoder().decode(Glance.self, from: Data(json.utf8)) }

    func testItReadsWhatSirisOSSends() throws {
        let g = try glance()
        XCTAssertEqual(g.taskList?.map { $0.when(today: today) }, ["2 days ago", "09:00", "Tomorrow"])
        XCTAssertEqual(g.taskList?.map { $0.isLate(today: today) }, [true, false, false])
        XCTAssertEqual(g.energy?.word, "Steady")
        XCTAssertEqual(g.energy?.timeline?.map(\.value), [80, 58])
        XCTAssertEqual(g.plants?.line, "2 to water")
        XCTAssertEqual(g.bins?.when(today: today), "Out tonight")
        // What's kept for when SirisOS can't be reached reads back the same.
        XCTAssertEqual(try JSONDecoder().decode(Glance.self, from: JSONEncoder().encode(g)), g)
    }

    func testAnOlderSirisOSLeavesThemOut() throws {
        let g = try JSONDecoder().decode(Glance.self, from: Data(#"{"tasks":{"count":0,"next":null}}"#.utf8))
        XCTAssertNil(g.taskList)
        XCTAssertNil(g.energy)
        XCTAssertNil(g.plants)
        XCTAssertNil(g.bins)
        XCTAssertNil(g.rested(on: today))
        XCTAssertEqual(g.ticked("x"), g)
        XCTAssertEqual(g.watered(["x"]), g)
    }

    func testAGlanceKeptOvernightIsStillRight() throws {
        let g = try glance()
        XCTAssertEqual(g.bins?.when(today: "2026-12-26"), "Collected today")
        XCTAssertNil(g.bins?.when(today: "2026-12-27"))
        XCTAssertEqual(g.bins?.when(today: "2026-12-20"), "Sat 26 Dec")
        XCTAssertEqual(g.rested(on: "2026-12-24"), 4)
        XCTAssertNil(g.rested(on: "2026-12-26"))  // yesterday's answer is never today's
        XCTAssertTrue(g.isFrom(today))
        XCTAssertFalse(g.isFrom("2026-12-26"))
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        XCTAssertEqual(Glance.day(try XCTUnwrap(WorkTime.date("2026-12-24T14:00:00Z")), timeZone: sydney), today)
    }

    func testEnergysLevelsAreMySETSTRAs() {
        XCTAssertEqual([5, 24, 25, 44, 45, 69, 70, 100].map { Glance.Energy(now: $0).word },
                       ["Drained", "Drained", "Low", "Low", "Steady", "Steady", "Charged", "Charged"])
    }

    func testPlantsInWords() {
        XCTAssertEqual(Glance.Plants(of: 0, due: []).line, "No plants yet")
        XCTAssertEqual(Glance.Plants(of: 2, due: [], next: .init(name: "Fern", days: 1)).line, "Fern tomorrow")
        XCTAssertEqual(Glance.Plants(of: 2, due: [], next: .init(name: "Fern", days: 4)).line, "Fern in 4 days")
        XCTAssertEqual(Glance.Plants(of: 1, due: []).line, "All watered")
    }

    func testATapShowsAtOnce() throws {
        let g = try glance()
        let ticked = g.ticked("sirisos:a")
        XCTAssertEqual(ticked.taskList?.map(\.id), ["sirisos:b", "sirisos:c"])
        XCTAssertEqual(ticked.tasks, .init(count: 1, next: "Post the parcel"))
        XCTAssertEqual(g.ticked("sirisos:c").tasks?.count, 2)  // this week's isn't in today's count
        XCTAssertNil(ticked.ticked("sirisos:b").tasks?.next)
        XCTAssertEqual(g.watered(["fern"]).plants?.due.map(\.id), ["basil"])
        XCTAssertEqual(g.rated(5, on: today).rested(on: today), 5)
        XCTAssertEqual(g.rated(3, on: "2026-12-26").rested(on: "2026-12-26"), 3)
    }

    func testTheTapsAreSent() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/plants/watered", (200, "{}"))
        server.on("/api/v1/health/rested", (200, "{}"))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        try await api.waterPlants(["fern", "basil"])
        try await api.rateRest(4, day: today)
        let sent = server.seen.compactMap { r in r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
        XCTAssertTrue(sent.contains { ($0["ids"] as? [String]) == ["fern", "basil"] })
        XCTAssertTrue(sent.contains { ($0["rating"] as? Int) == 4 && ($0["date"] as? String) == today })
    }

    func testTheAppsOwnScreensHaveLinks() {
        for path in [AppLink.fillUp, AppLink.trip, AppLink.receipt, "/talk", "/capture"] {
            XCTAssertEqual(AppLink.path(from: AppLink.url(path)), path)
        }
    }
}
