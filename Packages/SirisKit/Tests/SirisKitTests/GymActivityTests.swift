import XCTest
@testable import SirisKit

final class GymActivityTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_796_626_800)
    private var plan: GymPlan {
        GymPlan(routine: "r1", day: 0, title: "PPL: Push", gym: "home", exercises: [
            PlanExercise(exercise: "bench", name: "Bench Press", sets: 2, reps: "6-8", rest_s: 120, suggest: .init(weight: 60, reps: 8)),
            PlanExercise(exercise: "ohp", name: "Overhead Press", sets: 1, reps: "8-10", rest_s: 90, suggest: .init(weight: 40, reps: 10)),
        ])
    }
    private var planJSON: JSONValue { try! JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(plan)) }

    private func doc(_ session: JSONValue, rest: JSONValue? = nil) -> ActiveWorkout {
        ActiveWorkout(session: session, plan: planJSON, rest: rest, rev: 1, by: "web", ended: nil)
    }

    func testShowsTheSetYouAreOn() {
        let s = ActiveBridge.session(from: Workout(id: "w1", plan: plan, startedAt: start), plan: planJSON)
        let state = GymActivity.state(doc(s), unit: "kg", now: start)!
        XCTAssertEqual(state.exercise, "Bench Press")
        XCTAssertEqual(state.set, 1)
        XCTAssertEqual(state.sets, 2)
        XCTAssertEqual(state.target, "60 kg × 6")
        XCTAssertEqual(state.done, 0)
        XCTAssertEqual(state.total, 3)
        XCTAssertNil(state.restUntil)
        XCTAssertFalse(state.allDone)
    }

    func testTickingLogsTheSetAndStartsTheRest() {
        let now = start.addingTimeInterval(300)
        var s = ActiveBridge.session(from: Workout(id: "w1", plan: plan, startedAt: start), plan: planJSON)
        let (ticked, rest) = GymActivity.tick(doc(s), now: now)!
        let bench = ticked["entries"]!.array![0]["sets"]!.array!
        XCTAssertEqual(bench.map { $0["done"]?.bool }, [true, false])
        XCTAssertEqual(bench[0]["weight"]?.double, 60)
        XCTAssertEqual(bench[0]["reps"]?.int, 6)  // the bottom of 6-8, as the Watch shows
        XCTAssertEqual(rest?["total"]?.double, 120)
        XCTAssertEqual(rest?["next"]?.string, "Bench Press, set 2")

        s = ticked
        let state = GymActivity.state(doc(s, rest: rest), unit: "kg", now: now)!
        XCTAssertEqual(state.set, 2)
        XCTAssertEqual(state.restUntil, now.addingTimeInterval(120))
        XCTAssertEqual(state.done, 1)
    }

    func testChangingTheWeightGoesIntoTheNextSet() {
        let s = ActiveBridge.session(from: Workout(id: "w1", plan: plan, startedAt: start), plan: planJSON)
        let heavier = GymActivity.changeWeight(doc(s), by: 2.5, now: start)!
        XCTAssertEqual(GymActivity.state(doc(heavier), unit: "kg", now: start)?.target, "62.5 kg × 6")
        let (ticked, _) = GymActivity.tick(doc(heavier), now: start)!
        XCTAssertEqual(ticked["entries"]!.array![0]["sets"]!.array![0]["weight"]?.double, 62.5)
        XCTAssertEqual(GymActivity.changeWeight(doc(s), by: -100, now: start).flatMap { GymActivity.state(doc($0), unit: "kg", now: start)?.target },
                       "Bodyweight × 6")
    }

    func testNothingLeftToTickOnceEverySetIsDone() {
        var s = ActiveBridge.session(from: Workout(id: "w1", plan: plan, startedAt: start), plan: planJSON)
        for _ in 0..<3 { s = GymActivity.tick(doc(s), now: start)!.session }
        let state = GymActivity.state(doc(s), unit: "kg", now: start)!
        XCTAssertTrue(state.allDone)
        XCTAssertEqual(state.done, 3)
        XCTAssertNil(GymActivity.tick(doc(s), now: start))
        XCTAssertEqual(GymActivity.step(unit: "lb"), 5)
    }
}
