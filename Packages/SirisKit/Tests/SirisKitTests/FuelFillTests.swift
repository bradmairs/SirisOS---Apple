import XCTest
@testable import SirisKit

/// 0.21.0: a fill-up at the pump (SirisOS 12.66).
final class FuelFillTests: XCTestCase {
    func testTheServersRules() {
        var fill = FillDraft(date: "2026-12-23")
        XCTAssertEqual(fill.problem(), "How many litres?")
        fill.litres = 42.1
        XCTAssertEqual(fill.problem(), "What did it cost?")
        fill.amount = 84.2
        XCTAssertNil(fill.problem())  // the odometer can be left out
        fill.km = 80_000
        XCTAssertEqual(fill.problem(last: 81_090), "The odometer was already at 81090 km.")
        fill.km = 81_500
        XCTAssertNil(fill.problem(last: 81_090))
    }

    func testSaysWhatWasLogged() {
        XCTAssertEqual(FillDraft(date: "2026-12-23", litres: 42.1, amount: 84.2).summary, "42.1 L for $84.20, $2.00 a litre.")
        XCTAssertEqual(FillDraft(date: "2026-12-23", litres: 40, amount: 70).summary, "40 L for $70.00, $1.75 a litre.")
    }

    func testSendsIt() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/car/fills", (200, #"{"id":"exp_1"}"#))
        server.on("/api/v1/car", (200, #"{"today":"2026-12-23","odometer":{"km":81090.0,"date":"2026-12-20"},"fuel":{"recent_per_100":7.9}}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        try await api.addFill(FillDraft(date: "2026-12-23", litres: 42.1, amount: 84.2, km: 81_500, where: "Ampol"))
        let sent = server.body(server.seen.count - 1)
        XCTAssertEqual(sent["litres"] as? Double, 42.1)
        XCTAssertEqual(sent["full"] as? Bool, true)
        XCTAssertEqual(sent["where"] as? String, "Ampol")
        let car = try await api.carOverview()
        XCTAssertEqual(car.odometer?.km, 81090)
    }

    func testTheWidgetsLinkOpensTheAppsScreen() {
        XCTAssertEqual(AppLink.path(from: AppLink.url(AppLink.fillUp)), AppLink.fillUp)
    }

    func testTheMorningQuestionsButtonsAreKnownFromTheStart() {
        XCTAssertEqual(AppNotification.known.map(AppNotification.category), ["sirisos.rested-5.rested-4.rested-3.rested-2.rested-1"])
    }
}
