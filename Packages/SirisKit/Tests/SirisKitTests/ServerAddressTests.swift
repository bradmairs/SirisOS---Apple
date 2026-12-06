import XCTest
@testable import SirisKit

final class ServerAddressTests: XCTestCase {
    func testAddsHTTPSAndDropsTheSlash() throws {
        XCTAssertEqual(try ServerAddress.normalise(" SirisOS.home/ ").absoluteString, "https://sirisos.home")
        XCTAssertEqual(try ServerAddress.normalise("sirisos.home:8094").absoluteString, "https://sirisos.home:8094")
    }

    func testKeepsTypedHTTP() throws {
        XCTAssertEqual(try ServerAddress.normalise("http://192.168.1.20:8094/").absoluteString, "http://192.168.1.20:8094")
    }

    func testRejectsNothing() {
        XCTAssertThrowsError(try ServerAddress.normalise("   ")) { XCTAssertEqual($0 as? ServerAddress.Problem, .empty) }
        XCTAssertThrowsError(try ServerAddress.normalise("https://")) { XCTAssertEqual($0 as? ServerAddress.Problem, .invalid) }
    }
}
