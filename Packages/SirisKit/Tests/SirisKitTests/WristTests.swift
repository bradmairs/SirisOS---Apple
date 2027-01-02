import XCTest
@testable import SirisKit

/// 0.31.0: SirisOS on the Watch.
final class WristTests: XCTestCase {
    private let json = #"""
    {"at":"2026-12-02T07:10:00+11:00","date":"2026-12-02","readiness":{"score":78,"band":"Steady","without_sleep":false},
     "battery":{"now":62,"band":"Steady"},"strain":{"today":8.4,"target":[10,14]},
     "habits":[{"id":"h1","name":"Meditate","done":true,"streak":4},{"id":"h2","name":"Stretch","done":false,"streak":0}],
     "water_ml":750,"can_log":true,
     "tags":{"date":"2026-12-01","list":[{"key":"late_caffeine","label":"Late caffeine","on":true,"front":true,"from_health":true},
                                          {"key":"warm_room","label":"Warm room","on":false,"front":false,"from_health":false}]}}
    """#
    private var face: WristFace { try! JSONDecoder().decode(WristFace.self, from: Data(json.utf8)) }

    private func signedIn(_ server: FakeServer) -> APIClient {
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        return APIClient(store: MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone")), transport: server)
    }

    func testTheFaceIsReadFromSirisOS() async throws {
        let server = FakeServer()
        server.on("/api/v1/watch", (200, json))
        let f = try await signedIn(server).wristFace()
        XCTAssertEqual(f, face)
        XCTAssertEqual(f.habitsLine, "1 left")
        XCTAssertEqual(f.strain?.aim, "Aim for 10 to 14")
        XCTAssertEqual(f.waterLine, "750 ml")
        XCTAssertEqual(f.drawn, ["2026-12-02", "78", "62", "8.4", "1/2"])
    }

    func testAnythingCanBeMissing() throws {
        let f = try JSONDecoder().decode(WristFace.self, from: Data(#"{"at":"2026-12-02T07:10:00+11:00","date":"2026-12-02","readiness":null,"battery":null,"strain":null,"habits":[],"water_ml":null,"can_log":false,"tags":null}"#.utf8))
        XCTAssertNil(f.readiness)
        XCTAssertNil(f.habitsLine)
        XCTAssertEqual(f.drawn, ["2026-12-02", "-", "-", "-", "0/0"])
    }

    func testWater() {
        XCTAssertEqual([0, 250, 1000, 1250, 1500, 2050].map { WristFace.water($0) }, ["0 ml", "250 ml", "1 L", "1.25 L", "1.5 L", "2.05 L"])
    }

    func testYesterdaysNumbersNeverPassForTodays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        XCTAssertNotNil(face.on(WorkTime.date("2026-12-02T23:59:00+11:00")!, calendar: cal))
        XCTAssertNil(face.on(WorkTime.date("2026-12-03T00:00:00+11:00")!, calendar: cal))
    }

    func testATapShowsAtOnceAndOnlyChangesItself() {
        let ticked = face.applying(WristTap(kind: .habit, date: "2026-12-02", item: "h2"))
        XCTAssertEqual(ticked.habitsLine, "All done")
        XCTAssertEqual(face.applying(WristTap(kind: .habit, date: "2026-12-01", item: "h2")), face)  // for yesterday
        XCTAssertEqual(face.applying(WristTap(kind: .water, date: "2026-12-02", amount: 500)).waterMl, 1250)
        XCTAssertEqual(face.applying(WristTap(kind: .water, date: "2026-12-02", amount: -1000)).waterMl, 0)
        let tag = face.applying(WristTap(kind: .tag, date: "2026-12-01", item: "warm_room"))
        XCTAssertEqual(tag.tags?.list.map(\.on), [true, true])
    }

    func testATapWaitsOnTopOfWhateverArrivesUntilItsDealtWith() {
        var s = WristState(face: face)
        let tap = WristTap(id: "t1", kind: .water, date: "2026-12-02", amount: 250)
        s.tapped(tap)
        XCTAssertEqual(s.shown?.waterMl, 1000)
        var newer = face
        newer.at = "2026-12-02T08:00:00+11:00"
        s.received(newer)  // SirisOS hasn't got it yet
        XCTAssertEqual(s.shown?.waterMl, 1000)
        newer.at = "2026-12-02T08:05:00+11:00"
        newer.waterMl = 1000
        s.received(newer, handled: ["t1"])
        XCTAssertEqual(s.shown?.waterMl, 1000)  // counted once
        XCTAssertTrue(s.waiting.isEmpty)
        s.received(face)  // an old one, late
        XCTAssertEqual(s.shown?.waterMl, 1000)
    }

    func testATapThatWasTakenStaysAndOneTurnedDownGoesBack() {
        var s = WristState(face: face)
        s.tapped(WristTap(id: "a", kind: .habit, date: "2026-12-02", item: "h2"))
        s.settled("a", taken: true)
        XCTAssertEqual(s.shown?.habitsLeft, 0)
        s.tapped(WristTap(id: "b", kind: .water, date: "2026-12-02", amount: 250))
        s.settled("b", taken: false)
        XCTAssertEqual(s.shown?.waterMl, 750)
        s.tapped(WristTap(id: "c", kind: .habit, date: "2026-11-01", item: "h2"))
        s.tidy(now: WorkTime.date("2026-12-02T08:00:00+11:00")!)
        XCTAssertTrue(s.waiting.isEmpty)
    }

    private func outbox() -> WristOutbox {
        WristOutbox(file: FileManager.default.temporaryDirectory.appendingPathComponent("wrist-\(UUID().uuidString).json"))
    }

    func testThePhoneKeepsTapsUntilSirisOSIsThereAndSendsEachOnce() async {
        let box = outbox()
        let (a, b) = (WristTap(id: "a", kind: .habit, date: "2026-12-02", item: "h1"), WristTap(id: "b", kind: .water, date: "2026-12-02", amount: 250))
        await box.add(a); await box.add(b); await box.add(a)
        let none = await box.flush { _ in throw APIError.offline("no network") }
        XCTAssertEqual(none, [])
        var waiting = await box.waiting.map(\.id)
        XCTAssertEqual(waiting, ["a", "b"])
        let went = await box.flush { tap in if tap.id == "b" { throw APIError.server(status: 409, detail: "That water was for an earlier day, so it wasn't logged.") } }
        XCTAssertEqual(went, [.init(id: "a", refused: nil), .init(id: "b", refused: "That water was for an earlier day, so it wasn't logged.")])
        await box.add(a)  // the Watch's second copy, later
        waiting = await box.waiting.map(\.id)
        XCTAssertEqual(waiting, [])
        let handled = await box.handled
        XCTAssertEqual(handled, ["a", "b"])
    }

    func testAnOlderServerKeepsTheTapForLater() async {
        let box = outbox()
        await box.add(WristTap(id: "a", kind: .habit, date: "2026-12-02", item: "h1"))
        let went = await box.flush { _ in throw APIError.server(status: 404, detail: "Not Found") }
        XCTAssertEqual(went, [])
        let gone = await box.flush { _ in throw APIError.server(status: 404, detail: "That habit isn't on your list any more.") }
        XCTAssertEqual(gone.count, 1)
    }

    private final class Line: @unchecked Sendable {
        var sent: [WristAsk] = []
        var replies: [Result<WristAnswer, WristProblem>]
        init(_ replies: [Result<WristAnswer, WristProblem>]) { self.replies = replies }
        var talk: WristTalk {
            WristTalk(pause: {}, send: { ask in
                self.sent.append(ask)
                return try (self.replies.count > 1 ? self.replies.removeFirst() : self.replies[0]).get()
            })
        }
    }

    private func answer(done: Bool, _ say: String = "") -> Result<WristAnswer, WristProblem> {
        .success(WristAnswer(id: "q", done: done, conversationID: "c", say: say, error: nil, confirm: nil))
    }

    func testAQuestionIsFollowedToItsAnswer() async throws {
        let line = Line([.failure(.noPhone), answer(done: false), answer(done: false), answer(done: true, "It's off.")])
        let a = try await line.talk.run(.question("turn the lounge off", id: "q"))
        XCTAssertEqual(a.say, "It's off.")
        XCTAssertEqual(line.sent.map { $0.text != nil }, [true, true, false, false])
        XCTAssertTrue(line.sent.allSatisfy { $0.id == "q" })
    }

    func testAYesIsNeverSentTwiceByItself() async throws {
        let line = Line([.failure(.noPhone), answer(done: true, "Unlocked.")])
        _ = try await line.talk.run(.answer("q", yes: true, pin: "1234"))
        XCTAssertEqual(line.sent, [.answer("q", yes: true, pin: "1234"), .look("q")])
    }

    func testItGivesUpInTheEnd() async {
        let gone = Line([.failure(.noPhone)])
        do { _ = try await gone.talk.run(.question("hi", id: "q")); XCTFail("should give up") } catch { XCTAssertEqual(error as? WristProblem, .noPhone) }
        XCTAssertEqual(gone.sent.count, 4)
        let slow = Line([answer(done: false)])
        do { _ = try await slow.talk.run(.question("hi", id: "q")); XCTFail("should give up") } catch { XCTAssertEqual((error as? WristProblem)?.worthAnotherGo, false) }
        XCTAssertEqual(slow.sent.count, WristTalk.looks)
        let no = Line([.failure(WristProblem(text: "No.", worthAnotherGo: false))])
        do { _ = try await no.talk.run(.question("hi", id: "q")); XCTFail("should stop") } catch { XCTAssertEqual(no.sent.count, 1) }
    }

    func testEachAskGoesToItsOwnRoute() async throws {
        let server = FakeServer(), id = UUID().uuidString
        let body = #"{"id":"x","done":true,"conversation_id":"c1","say":"","error":null,"confirm":{"title":"Lock door","details":"Door: back","needs":"pin","note":"SirisAI needs your approval PIN."}}"#
        for path in ["/api/v1/watch/ask", "/api/v1/watch/ask/\(id)", "/api/v1/watch/ask/\(id)/answer"] { server.on(path, (200, body)) }
        let api = signedIn(server)
        let a = try await api.wristAsk(.question("unlock the back door", id: id))
        XCTAssertEqual(a.confirm?.needsPIN, true)
        _ = try await api.wristAsk(.look(id))
        _ = try await api.wristAsk(.answer(id, yes: true, pin: "1234"))
        do { _ = try await api.wristAsk(.look("../tasks")); XCTFail("not one of ours") } catch {}
    }

    func testTheFaceOpensItsPage() {
        for p in WristPage.allCases { XCTAssertEqual(WristPage(p.url), p) }
        XCTAssertNil(WristPage(WristPage.home))
        XCTAssertNil(WristPage(URL(string: "sirisos://open?path=/tasks")!))
    }
}
