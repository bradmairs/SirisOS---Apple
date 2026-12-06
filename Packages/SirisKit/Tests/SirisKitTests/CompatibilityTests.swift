import XCTest
@testable import SirisKit

final class CompatibilityTests: XCTestCase {
    func testVersionsCompareAsNumbers() {
        XCTAssertLessThan(Version("12.9.0"), Version("12.10.0"))
        XCTAssertLessThan(Version("0.1"), Version("0.1.1"))
        XCTAssertEqual(Version("12.21"), Version("12.21.0"))
    }

    func testSaysWhichSideToUpdate() {
        XCTAssertEqual(Compatibility.check(server: "12.20.0", appMinimum: nil, app: "0.1.0", minimumServer: "12.21.0"),
                       .updateServer(needs: "12.21.0", has: "12.20.0"))
        XCTAssertEqual(Compatibility.check(server: "13.0.0", appMinimum: "0.2.0", app: "0.1.9", minimumServer: "12.21.0"),
                       .updateApp(needs: "0.2.0", has: "0.1.9"))
        XCTAssertEqual(Compatibility.check(server: "12.22.0", appMinimum: "0.1.0", app: "0.1.0", minimumServer: "12.21.0"), .fine)
        XCTAssertEqual(Compatibility.check(server: nil, appMinimum: nil, app: "0.1.0"), .fine, "a 12.21 server doesn't say")
        XCTAssertNotNil(Compatibility.Verdict.updateApp(needs: "0.2.0", has: "0.1.0").message)
    }
}
