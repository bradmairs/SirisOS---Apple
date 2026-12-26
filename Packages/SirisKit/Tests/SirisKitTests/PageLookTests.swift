import XCTest
@testable import SirisKit

/// 0.28.1: telling SirisOS's page from a black or wrong one.
final class PageLookTests: XCTestCase {
    func testWhatThePageSays() {
        XCTAssertEqual(PageLook(said: #"{"type":"text/html","path":"/health","filled":true}"#), .good)
        XCTAssertEqual(PageLook(said: #"{"type":"text/html","path":"/health","filled":false}"#), .empty)
        XCTAssertEqual(PageLook(said: #"{"type":"application/json","path":"/health","filled":false}"#), .notTheApp, "the server's check, not Health")
        XCTAssertEqual(PageLook(said: #"{"type":"text/html","path":"blank","filled":false}"#), .empty, "nothing loaded at all")
        XCTAssertNil(PageLook(said: nil))
        XCTAssertNil(PageLook(said: "undefined"))
    }

    func testFilesAndTheAPIAreLeftAlone() {
        XCTAssertEqual(PageLook.judge(type: "application/pdf", path: "/api/v1/life/documents/1/files/scan.pdf", filled: false), .good)
        XCTAssertEqual(PageLook.judge(type: "application/pdf", path: "/things", filled: false), .good)
        XCTAssertEqual(PageLook.judge(type: "text/html", path: "/docs", filled: false), .good)
        XCTAssertEqual(PageLook.judge(type: "application/json", path: "/openapi.json", filled: false), .good)
        XCTAssertFalse(PageLook.isAnswer(type: "application/json", path: "/api/v1/tasks"))
        XCTAssertFalse(PageLook.isAnswer(type: "text/html; charset=utf-8", path: "/health"))
        XCTAssertTrue(PageLook.isAnswer(type: "application/json", path: "/health"))
    }

    func testAPageThatKeepsClosingStops() {
        var reopens = PageReopens()
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(reopens.allow(now: start))
        XCTAssertTrue(reopens.allow(now: start + 5))
        XCTAssertTrue(reopens.allow(now: start + 10))
        XCTAssertFalse(reopens.allow(now: start + 15))
        XCTAssertTrue(reopens.allow(now: start + 61), "a minute on, it may try again")
    }
}
