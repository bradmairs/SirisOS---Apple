import XCTest
@testable import SirisKit

final class PhotoReceiptsTests: XCTestCase {
    private let now = ISODate.parse("2026-12-27T14:00:00Z")!

    private func state(have: [String] = []) -> PhotoReceiptsState {
        PhotoReceiptsState(on: true, days: 30, have: have, ready: [], filed: [], waiting: 0)
    }

    func testLooksOnlyAtNewPhotosItMayDelete() {
        let day = { (n: Double) in self.now.addingTimeInterval(-n * 86_400) }
        let photos = [
            ReceiptCandidate(id: "older", taken: day(3)),
            ReceiptCandidate(id: "newer", taken: day(1)),
            ReceiptCandidate(id: "old", taken: day(31)),
            ReceiptCandidate(id: "had", taken: day(2)),
            ReceiptCandidate(id: "looked", taken: day(2)),
            ReceiptCandidate(id: "screenshot", taken: day(2), screenshot: true),
            ReceiptCandidate(id: "favourite", taken: day(2), favourite: true),
            ReceiptCandidate(id: "shared", taken: day(2), deletable: false),
        ]
        let picked = ReceiptPicker.toLookAt(photos, state: state(have: ["had"]), looked: ["looked"], now: now)
        XCTAssertEqual(picked.map(\.id), ["newer", "older"])
    }

    func testWhatReadsLikeAReceipt() {
        XCTAssertTrue(ReceiptPicker.looksLikeReceipt(["SAMPLE FUEL", "ABN 00 000 000 000", "Unleaded 91", "42.50 L", "TOTAL $80.40"]))
        XCTAssertTrue(ReceiptPicker.looksLikeReceipt(["Tax Invoice", "Drill", "1,199.00", "EFTPOS"]))
        XCTAssertFalse(ReceiptPicker.looksLikeReceipt([]))
        XCTAssertFalse(ReceiptPicker.looksLikeReceipt(["Unleaded 189.9", "Diesel 201.9"]))         // the price board
        XCTAssertFalse(ReceiptPicker.looksLikeReceipt(["Flat white", "5.50"]))                       // a menu
        XCTAssertFalse(ReceiptPicker.looksLikeReceipt(["Totally exchanged", "12.50"]))               // words inside words
        XCTAssertFalse(ReceiptPicker.looksLikeReceipt(["Total paid by EFTPOS"]))                     // no amount
    }

    func testTheAlbumHoldsExactlyWhatMayGo() {
        let change = ReceiptPicker.album(now: ["a", "stale"], ready: ["a", "b"])
        XCTAssertEqual(change.add, ["b"])
        XCTAssertEqual(change.remove, ["stale"])
        XCTAssertEqual(ReceiptPicker.gone(filed: ["a", "b"], inLibrary: ["b"]), ["a"])
    }

    func testTheNextNight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        XCTAssertEqual(ReceiptPicker.nextNight(after: now, calendar: calendar), ISODate.parse("2026-12-28T14:00:00Z"))   // it's 1 am now: tomorrow
        XCTAssertEqual(ReceiptPicker.nextNight(after: now.addingTimeInterval(-60), calendar: calendar), now)
    }

    func testAsksSendsAndSaysWhatsGone() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/photo-receipts/phone", (200, #"{"on":true,"days":30,"have":["A/L0/001"],"filed":["A/L0/001"],"waiting":1,"ready":[{"id":"pr_1","apple":"A/L0/001","shop":"Sample Fuel","total":80.4,"bought":"2026-12-26","place":"Car logbook"}]}"#))
        server.on("/api/v1/photo-receipts", (200, #"{"id":"pr_2","state":"waiting","skipped":false}"#))
        server.on("/api/v1/photo-receipts/gone", (200, #"{"deleted":1}"#))
        server.on("/api/v1/photo-receipts/pr_1/leave", (200, #"{"ok":true}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        let got = try await api.photoReceipts(album: false)
        XCTAssertEqual(got.ready.first?.title, "Sample Fuel, $80.40")
        XCTAssertEqual(got.waiting, 1)
        let upload = ReceiptPhotoUpload(apple: "B/L0/001", taken: now, jpeg: Data([0xFF, 0xD8, 0xFF]))
        try await api.sendReceiptPhoto(upload)
        XCTAssertTrue(server.seen.last?.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") ?? false)
        let text = String(decoding: upload.form(boundary: "B", zone: TimeZone(identifier: "Australia/Melbourne")!).finished(), as: UTF8.self)
        XCTAssertTrue(text.contains("name=\"apple\"\r\n\r\nB/L0/001\r\n") && text.contains("name=\"taken\"\r\n\r\n2026-12-28T01:00:00+11:00\r\n"))
        try await api.receiptPhotosGone(["A/L0/001"])
        try await api.leaveReceiptPhoto("pr_1")
    }
}
