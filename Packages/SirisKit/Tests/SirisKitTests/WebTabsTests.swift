import XCTest
@testable import SirisKit

/// 0.17.0: the tab bar SirisOS 12.47 hands the app.
final class WebTabsTests: XCTestCase {
    func testReadsThePagesMessage() {
        let tabs = WebTabs(message: [
            "type": "tabs",
            "tabs": [
                ["to": "/", "label": "Home", "symbol": "house"],
                ["to": "/brain", "label": "Siris", "symbol": "brain", "badge": "2 waiting in the brain"],
                ["to": "/new", "label": "New"],
            ],
            "active": NSNumber(value: 1),
            "hidden": false,
        ])
        XCTAssertEqual(tabs?.tabs, [
            WebTab(to: "/", label: "Home", symbol: "house"),
            WebTab(to: "/brain", label: "Siris", symbol: "brain", badge: "2 waiting in the brain"),
            WebTab(to: "/new", label: "New", symbol: WebTabs.fallbackSymbol),
        ])
        XCTAssertEqual(tabs?.active, 1)
        XCTAssertEqual(tabs?.showing, true)
    }

    func testIgnoresOtherMessagesAndBadTabs() {
        XCTAssertNil(WebTabs(message: ["type": "session"]))
        let tabs = WebTabs(message: ["type": "tabs", "tabs": [["to": "https://elsewhere", "label": "X"], ["to": "/", "label": ""], "nope"], "active": 4])
        XCTAssertEqual(tabs?.tabs, [])
        XCTAssertEqual(tabs?.active, -1)
        XCTAssertEqual(tabs?.showing, false)
    }

    func testHiddenOrEmptyShowsNoBar() {
        let one = [WebTab(to: "/", label: "Home")]
        XCTAssertFalse(WebTabs(tabs: one, active: 0, hidden: true).showing)
        XCTAssertFalse(WebTabs(tabs: [], active: -1, hidden: false).showing)
        XCTAssertFalse(WebTabs.none.showing)
    }

    func testKeepsToFiveTabs() {
        let many = (0..<9).map { ["to": "/t\($0)", "label": "T\($0)"] }
        XCTAssertEqual(WebTabs(message: ["type": "tabs", "tabs": many, "active": 0])?.tabs.count, WebTabs.most)
    }

    func testHidingKeepsTheTabs() {
        let tabs = WebTabs(tabs: [WebTab(to: "/", label: "Home")], active: 0, hidden: false)
        XCTAssertEqual(tabs.hiding, WebTabs(tabs: tabs.tabs, active: 0, hidden: true))
        XCTAssertFalse(tabs.hiding.showing)
    }

    func testATapMovesStraightThere() {
        let tabs = WebTabs(tabs: [WebTab(to: "/", label: "Home"), WebTab(to: "/brain", label: "Siris")], active: 0, hidden: false)
        XCTAssertEqual(tabs.choosing("/brain").active, 1)
        XCTAssertEqual(tabs.choosing("/elsewhere").active, 0)
    }

    func testTheTabUnderAFinger() {
        XCTAssertEqual(WebTabs.index(at: 10, width: 500, count: 5), 0)
        XCTAssertEqual(WebTabs.index(at: 250, width: 500, count: 5), 2)
        XCTAssertEqual(WebTabs.index(at: 499, width: 500, count: 5), 4)
        XCTAssertEqual(WebTabs.index(at: 700, width: 500, count: 5), 4)
        XCTAssertEqual(WebTabs.index(at: -20, width: 500, count: 5), 0)
        XCTAssertEqual(WebTabs.index(at: 10, width: 500, count: 0), -1)
    }

    func testTheTapIsASafeJavaScriptString() {
        // The path goes in as a JSON string, so a quote in it can't end the call early.
        func argument(_ script: String) -> String? {
            let open = "window.sirisosTab && window.sirisosTab(", close = ");"
            guard script.hasPrefix(open), script.hasSuffix(close) else { return nil }
            let json = "[" + String(script.dropFirst(open.count).dropLast(close.count)) + "]"
            return (try? JSONSerialization.jsonObject(with: Data(json.utf8))).flatMap { ($0 as? [String])?.first }
        }
        XCTAssertEqual(argument(WebTabs.tapScript("/brain")), "/brain")
        XCTAssertEqual(argument(WebTabs.tapScript("/x\"); alert(1); (\"")), "/x\"); alert(1); (\"")
    }

    /// The page you're on: Shake to undo keeps out of a workout by it, and signed out is on no page.
    func testKnowsThePageYoureOn() {
        let tabs = [["to": "/", "label": "Home"], ["to": "/tasks", "label": "Tasks"]]
        let page = WebTabs(message: ["type": "tabs", "tabs": tabs, "active": 1, "hidden": false, "path": "/gym/workout"])!
        XCTAssertEqual(page.path, "/gym/workout")
        XCTAssertEqual(page.hiding.path, "/gym/workout")
        XCTAssertNil(page.signedOut.path)
        XCTAssertEqual(page.choosing("/tasks").path, "/tasks")
        XCTAssertNil(WebTabs(message: ["type": "tabs", "tabs": tabs, "active": 1])!.path, "an older SirisOS doesn't say")
    }

    func testOnlySirisAIsTabHasTheStar() {
        let bar = ["/", "/assistant", "/brain", "/brief", "/home"].map { WebTab(to: $0, label: "x", symbol: "sparkles") }
        XCTAssertEqual(bar.filter(\.isSirisAI).map(\.to), ["/assistant"])
    }
}
