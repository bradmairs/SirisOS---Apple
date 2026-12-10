import XCTest
@testable import SirisKit

final class TrailPhotosTests: XCTestCase {
    let walk = PhotoWalk(id: "w_0123456789ab", start: "2026-12-01T07:00:00+11:00", end: "2026-12-01T08:15:00.250000+11:00",
                         room: 2, have: ["gone"], route: [[-37.78, 145.0], [-37.79, 145.01]])

    func testReadsPythonTimes() {
        XCTAssertEqual(ISODate.parse("2026-12-01T07:00:00+11:00"), ISODate.parse("2026-11-30T20:00:00Z"))
        XCTAssertEqual(ISODate.parse("2026-11-30T20:00:00.123456+00:00"), ISODate.parse("2026-11-30T20:00:00Z"))
        XCTAssertEqual(ISODate.parse("2026-11-30T20:00:00"), ISODate.parse("2026-11-30T20:00:00Z"), "no offset: UTC")
        XCTAssertNil(ISODate.parse("yesterday"))
    }

    func testPicksPhotosOnTheWalk() {
        let start = walk.startDate!
        let at = { (m: Double) in start.addingTimeInterval(m * 60) }
        let photos = [
            PhotoCandidate(id: "late", taken: at(120)),                                  // long after
            PhotoCandidate(id: "sydney", taken: at(10), lat: -33.86, lon: 151.2),        // far from the route
            PhotoCandidate(id: "gone", taken: at(12)),                                   // removed before
            PhotoCandidate(id: "b", taken: at(30), lat: -37.785, lon: 145.004),          // on the route
            PhotoCandidate(id: "a", taken: at(-10)),                                     // just before, no location
            PhotoCandidate(id: "c", taken: at(40)),                                      // no room left
        ]
        let picked = TrailPhotoPicker.pick(photos, for: walk, nearMinutes: 20, nearRouteM: 2000).map(\.id)
        XCTAssertEqual(picked, ["a", "b"])
        XCTAssertEqual(TrailPhotoPicker.pick(photos, for: PhotoWalk(id: "w", start: walk.start, end: walk.end, room: 0), nearMinutes: 20, nearRouteM: 2000), [])
    }

    func testTheUploadForm() throws {
        let upload = WalkPhotoUpload(walkID: "w_0123456789ab", apple: "ABC/L0/001", full: Data([0xFF, 0xD8, 1]), thumb: Data([0xFF, 0xD8, 2]),
                                     taken: ISODate.parse("2026-11-30T20:00:00Z")!, lat: -37.78, lon: 145.0, width: 4032, height: 3024)
        let form = upload.form(boundary: "B", zone: TimeZone(identifier: "Australia/Melbourne")!)
        let text = String(decoding: form.finished(), as: UTF8.self)
        XCTAssertEqual(form.contentType, "multipart/form-data; boundary=B")
        XCTAssertTrue(text.contains("name=\"photo\"; filename=\"photo.jpg\"\r\nContent-Type: image/jpeg"))
        XCTAssertTrue(text.contains("name=\"taken\"\r\n\r\n2026-12-01T07:00:00+11:00\r\n"))
        XCTAssertTrue(text.contains("name=\"apple\"\r\n\r\nABC/L0/001\r\n"))
        XCTAssertTrue(text.contains("name=\"w\"\r\n\r\n4032\r\n"))
        XCTAssertTrue(text.hasSuffix("--B--\r\n"))
    }

    func testSendsAPhoto() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        server.on("/api/v1/trails/w_0123456789ab/photos", (200, #"{"id":"p_0123456789","skipped":true}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server)
        let upload = WalkPhotoUpload(walkID: "w_0123456789ab", apple: "X", full: Data([0xFF, 0xD8]), thumb: Data([0xFF, 0xD8]),
                                     taken: Date(), lat: nil, lon: nil, width: nil, height: nil)
        let result = try await api.uploadWalkPhoto(upload)
        XCTAssertEqual(result.skipped, true)
        XCTAssertTrue(server.seen.last?.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") ?? false)
    }
}
