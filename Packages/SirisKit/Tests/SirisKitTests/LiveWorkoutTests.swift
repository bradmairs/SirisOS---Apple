import XCTest
@testable import SirisKit

final class LiveWorkoutTests: XCTestCase {
    let plan = GymPlan(routine: "r1", day: 0, title: "Push", gym: nil, exercises: [
        PlanExercise(exercise: "bench", name: "Bench Press", sets: 2, reps: "8", rest_s: 90),
        PlanExercise(exercise: "ohp", name: "Overhead Press", sets: 1, reps: "10", rest_s: 60),
    ], mode_note: nil)

    /// 0.12.7: the iPhone ends the live bar itself when it learns the workout's over, without the Watch's message.
    func testTheIPhoneCanEndTheLiveWorkoutItself() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var workout = Workout(id: "w1", plan: plan, startedAt: t0)
        workout.logSet(weight: 80, reps: 8, at: t0)
        var feed = LiveWorkoutFeed()
        feed.receive(WatchMessage.live(workout, heartRate: 120, at: t0), now: t0)
        feed.end("other", how: "finished")
        XCTAssertTrue(feed.isLive, "another workout's end changes nothing")
        feed.end("w1", how: "finished")
        XCTAssertFalse(feed.isLive)
        XCTAssertEqual(feed.heartRate, 0)
        XCTAssertEqual(feed.ended?.id, "w1", "the summary shows")
        feed.receive(WatchMessage.ended("w1", how: .finished), now: t0)  // the Watch's own message, late
        XCTAssertEqual(feed.ended?.id, "w1")
        XCTAssertFalse(feed.isLive)
    }

    func testTheIPhoneFollowsTheWatch() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var workout = Workout(id: "w1", plan: plan, startedAt: t0)
        var feed = LiveWorkoutFeed()
        XCTAssertTrue(feed.isQuiet(now: t0))

        // The message goes through WatchConnectivity as a plist: Data, Double and String survive.
        feed.receive(WatchMessage.live(workout, heartRate: 98, at: t0), now: t0)
        XCTAssertEqual(feed.workout?.id, "w1")
        XCTAssertEqual(feed.heartRate, 98)

        feed.receive(WatchMessage.beat(120, workoutID: "w1", at: t0.addingTimeInterval(5)), now: t0.addingTimeInterval(5))
        feed.receive(WatchMessage.beat(140, workoutID: "other", at: t0.addingTimeInterval(6)), now: t0.addingTimeInterval(6))  // not this one
        XCTAssertEqual(feed.beats.map(\.bpm), [98, 120])
        XCTAssertEqual(feed.averageHeartRate, 109)
        XCTAssertEqual(feed.maxHeartRate, 120)

        workout.logSet(weight: 80, reps: 8, at: t0.addingTimeInterval(60))
        feed.receive(WatchMessage.live(workout, heartRate: 0, at: t0.addingTimeInterval(60)), now: t0.addingTimeInterval(60))
        XCTAssertEqual(feed.workout?.setsLogged, 1)
        XCTAssertEqual(feed.workout?.setsPlanned, 3)
        XCTAssertEqual(feed.workout?.volume, 640)
        XCTAssertNotNil(feed.workout?.rest)
        XCTAssertFalse(feed.isQuiet(now: t0.addingTimeInterval(100)))
        XCTAssertTrue(feed.isQuiet(now: t0.addingTimeInterval(200)))

        feed.receive(WatchMessage.ended("w1"), now: t0.addingTimeInterval(300))
        XCTAssertFalse(feed.isLive)
        XCTAssertEqual(feed.ended?.id, "w1")
        XCTAssertEqual(feed.beats.count, 2)  // kept for the summary

        // The next workout starts a fresh line.
        feed.receive(WatchMessage.live(Workout(id: "w2", plan: plan, startedAt: t0), heartRate: 90, at: t0.addingTimeInterval(400)))
        XCTAssertEqual(feed.beats.map(\.bpm), [90])
        XCTAssertNil(feed.ended)
        XCTAssertFalse(feed.receive(["something": "else"]))
    }
}
