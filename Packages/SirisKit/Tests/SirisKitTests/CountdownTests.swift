import XCTest
@testable import SirisKit

final class CountdownTests: XCTestCase {
    func testARestStillGoingCountsDownToItsEnd() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let range = Countdown.range(to: now.addingTimeInterval(72), now: now)
        XCTAssertEqual(range.lowerBound, now)
        XCTAssertEqual(range.upperBound.timeIntervalSince(now), 72)
    }

    /// 0.12.2: a rest that has just run out made `Date()...until` trap, closing SirisGym on the Watch mid-workout.
    func testARestThatHasRunOutIsAnEmptyRangeNotACrash() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let range = Countdown.range(to: now.addingTimeInterval(-0.001), now: now)
        XCTAssertEqual(range.lowerBound, range.upperBound)
    }
}
