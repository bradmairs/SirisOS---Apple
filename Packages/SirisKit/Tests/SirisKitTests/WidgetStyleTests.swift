import XCTest
@testable import SirisKit

/// The widgets' look (0.25.0).
final class WidgetStyleTests: XCTestCase {
    func testAnythingUnknownIsTheStandardLook() {
        XCTAssertEqual(WidgetStyle(stored: nil), .glass)
        XCTAssertEqual(WidgetStyle(stored: "from a later version"), .glass)
        XCTAssertEqual(WidgetStyle(stored: "bold"), .bold)
        XCTAssertEqual(WidgetStyle.allCases.map(\.rawValue), ["glass", "bold"], "what phones have kept")
    }

    func testABarInPiecesNeverLooksDoneEarlyOrEmptyOnceStarted() {
        XCTAssertEqual(SegmentBar.filled(0, of: 14), 0)
        XCTAssertEqual(SegmentBar.filled(0.01, of: 14), 1)
        XCTAssertEqual(SegmentBar.filled(0.99, of: 14), 13)
        XCTAssertEqual(SegmentBar.filled(1.4, of: 14), 14)
        XCTAssertEqual(SegmentBar.filled(0.5, of: 0), 0)
    }
}
