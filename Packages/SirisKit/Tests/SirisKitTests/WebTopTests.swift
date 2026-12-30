import XCTest
@testable import SirisKit

/// 0.30.0: the top bar's buttons, as SirisOS hands them over.
final class WebTopTests: XCTestCase {
    func testReadsThePagesMessage() throws {
        let top = try XCTUnwrap(WebTop(message: [
            "type": "top",
            "buttons": [
                ["id": "menu", "label": "Open menu", "symbol": "line.3.horizontal", "leading": true],
                ["id": "search", "label": "Search everything", "symbol": "magnifyingglass"],
                ["id": "", "label": "Nothing"], "nope",
            ],
            "middle": NSNumber(value: 89), "side": NSNumber(value: 16.5), "hidden": false,
        ]))
        XCTAssertEqual(top.leading.map(\.id), ["menu"])
        XCTAssertEqual(top.trailing.map(\.id), ["search"])
        XCTAssertEqual(top.middle, 89)
        XCTAssertEqual(top.side, 16.5)
        XCTAssertTrue(top.showing)
        XCTAssertFalse(top.hiding.showing)
        XCTAssertEqual(top.hiding.buttons, top.buttons)
    }

    func testShowsNothingUntilThePageSaysWhere() {
        XCTAssertNil(WebTop(message: ["type": "tabs", "tabs": []]))
        XCTAssertFalse(WebTop.none.showing)
        XCTAssertFalse(WebTop(buttons: [WebTopButton(id: "a", label: "A", symbol: "mic")], middle: 0, side: 0, hidden: false).showing)
    }

    func testATapCantRunAnythingElse() {
        XCTAssertEqual(WebTop.tapScript("search"), "window.sirisosTop && window.sirisosTop(\"search\");")
        XCTAssertTrue(WebTop.tapScript("\");alert(1);(\"").contains("\\\""))
    }
}
