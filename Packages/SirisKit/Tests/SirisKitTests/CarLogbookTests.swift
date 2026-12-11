import XCTest
@testable import SirisKit

/// 0.13.0: a work trip from the Home Screen, and a receipt read by SirisAI (SirisOS 12.33 and 12.34).
final class CarLogbookTests: XCTestCase {
    private func api(_ server: FakeServer) -> APIClient {
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        return APIClient(store: store, transport: server)
    }

    func testTodaysTripStartsWhereTheLastEnded() throws {
        let start = try JSONDecoder().decode(CarStart.self, from: Data(#"{"latest_km":81090.0,"defaults":{"destination":"Shepparton","purpose":"GVW secondment"},"trips":3}"#.utf8))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 8))!
        let trip = TripDraft.from(start, on: day, calendar: calendar)
        XCTAssertEqual(trip, TripDraft(date: "2026-12-11", start_km: 81090, destination: "Shepparton", purpose: "GVW secondment"))
        XCTAssertEqual(trip.problem, "Both odometer readings, start and end.")
    }

    func testANewCarHasNoReadingYet() throws {
        let start = try JSONDecoder().decode(CarStart.self, from: Data(#"{"latest_km":null,"defaults":{"destination":"","purpose":""}}"#.utf8))
        XCTAssertNil(TripDraft.from(start, on: Date()).start_km)
    }

    func testTheServersRules() {
        var trip = TripDraft(date: "2026-12-11", start_km: 81090, end_km: 81180.04)
        XCTAssertNil(trip.problem)
        XCTAssertEqual(trip.km, 90)
        trip.end_km = 81000
        XCTAssertEqual(trip.problem, "The end reading has to be more than the start.")
        XCTAssertNil(trip.km)
        trip.end_km = 85000
        XCTAssertEqual(trip.problem, "Over 3,000 km in one trip: check the readings.")
    }

    func testDays() {
        XCTAssertEqual(CarDay.short("2026-12-10"), "10 Dec")
        XCTAssertNil(CarDay.short("soon"))
    }

    func testSendsATrip() async throws {
        let server = FakeServer()
        server.on("/api/v1/tax/car/trips", (200, #"{"id":"trip_1","date":"2026-12-11","km":90.0,"destination":"Shepparton","start_km":81090.0,"end_km":81180.0}"#))
        let saved = try await api(server).addCarTrip(TripDraft(date: "2026-12-11", start_km: 81090, end_km: 81180, destination: "Shepparton", purpose: "GVW"))
        XCTAssertEqual(saved.km, 90)
        let sent = server.body(server.seen.count - 1)
        XCTAssertEqual(sent["start_km"] as? Double, 81090)
        XCTAssertEqual(sent["end_km"] as? Double, 81180)
        XCTAssertEqual(sent["destination"] as? String, "Shepparton")
    }

    func testAReceiptIsSentAsAFileAndSummed() async throws {
        let server = FakeServer()
        server.on("/api/v1/tax/car/expenses/read", (200, #"{"expense":{"id":"exp_1","date":"2026-12-10","vendor":"Ampol","kind":"fuel","amount":84.2,"check":true},"read":{},"same_as":null}"#))
        let read = try await api(server).readCarReceipt(ReceiptUpload(data: Data([0xFF, 0xD8]), filename: "receipt.jpg", type: "image/jpeg"))
        XCTAssertEqual(read.summary, "Ampol, 10 Dec: $84.20 (fuel). Check it in the car logbook.")
        let request = server.seen.last!
        XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") ?? false)
        XCTAssertTrue(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("name=\"file\"; filename=\"receipt.jpg\""))
    }

    func testAReceiptThatMayBeADuplicateSaysSo() throws {
        let read = try JSONDecoder().decode(ReadReceipt.self, from: Data(#"{"expense":{"vendor":"Ampol","amount":null},"same_as":{"id":"exp_0"}}"#.utf8))
        XCTAssertEqual(read.summary, "Ampol: no total found. It may be one you already have. Check it in the car logbook.")
    }
}
