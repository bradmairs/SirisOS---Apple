import XCTest
@testable import SirisKit

final class WorkoutTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    var plan: GymPlan {
        GymPlan(routine: "r1", day: 0, title: "Push: A", gym: "g1", exercises: [
            PlanExercise(exercise: "bench", name: "Bench Press", sets: 2, reps: "6-8", rest_s: 120,
                         suggest: .init(weight: 80, reps: 8, per_set: [80, 77.5])),
            PlanExercise(exercise: "ohp", name: "Overhead Press", sets: 1, reps: "8-12", rest_s: 90, suggest: .init(weight: 40)),
        ])
    }

    func testFollowsThePlanAndRests() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        XCTAssertEqual(w.current?.exercise, "bench")
        XCTAssertEqual(w.nextWeight, 80)
        XCTAssertEqual(w.nextReps, 6, "the bottom of the range with no last time, as the iPhone starts it")

        w.logSet(weight: 80, reps: 8, at: start.addingTimeInterval(60))
        XCTAssertEqual(w.rest?.until, start.addingTimeInterval(180))
        XCTAssertEqual(w.rest?.next, "Bench Press, set 2")
        XCTAssertEqual(w.nextWeight, 77.5, "the second set's own weight")

        w.logSet(weight: 77.5, reps: 7, at: start.addingTimeInterval(240))
        XCTAssertEqual(w.current?.exercise, "ohp", "moves on after the planned sets")
        XCTAssertEqual(w.rest?.until, start.addingTimeInterval(360), "rests as long as bench asks")
        XCTAssertEqual(w.rest?.next, "Overhead Press, set 1")
        XCTAssertEqual(w.nextReps, 8, "the bottom of the range when there is no last time")

        w.logSet(weight: 40, reps: 10, at: start.addingTimeInterval(400))
        XCTAssertNil(w.rest, "no rest after the last set")
        w.finish(at: start.addingTimeInterval(420))

        let s = w.session
        XCTAssertEqual(s.id, "w1")
        XCTAssertEqual(s.routine_id, "r1")
        XCTAssertEqual(s.day, 0)
        XCTAssertEqual(s.entries.map(\.exercise), ["bench", "ohp"])
        XCTAssertEqual(s.entries[0].sets.map(\.weight), [80, 77.5])
        XCTAssertEqual(s.entries[0].sets[0].at, GymTime.stamp(start.addingTimeInterval(60)))
        XCTAssertEqual(s.started_at, "2027-01-15T08:00:00Z")
    }

    /// 0.6.0: each set starts at the numbers the iPhone shows: last session's same set first.
    func testSetsStartFromLastTimeLikeTheIPhone() {
        let p = GymPlan(routine: "r1", day: 0, title: "Push: A", gym: "g1", exercises: [
            PlanExercise(exercise: "bench", name: "Bench Press", sets: 3, reps: "6-8", rest_s: 90,
                         suggest: .init(weight: 82.5, reps: 8), last: [.init(weight: 80, reps: 8), .init(weight: 80, reps: 7)]),
        ])
        var w = Workout(id: "w1", plan: p, startedAt: start)
        XCTAssertEqual(w.nextWeight, 80)
        XCTAssertEqual(w.nextReps, 8)
        w.logSet(weight: 80, reps: 8, at: start)
        XCTAssertEqual(w.nextWeight, 80)
        XCTAssertEqual(w.nextReps, 7)
        w.logSet(weight: 80, reps: 7, at: start)
        XCTAssertEqual(w.nextWeight, 82.5, "no third set last time: the suggestion")
        XCTAssertEqual(w.nextReps, 6)
    }

    func testThePlanDecodesLastTime() throws {
        let json = #"{"exercise":"bench","name":"Bench","sets":2,"reps":"6-8","rest_s":90,"last":[{"weight":80,"reps":8,"done":true,"type":"normal","rir":2}]}"#
        let ex = try JSONDecoder().decode(PlanExercise.self, from: Data(json.utf8))
        XCTAssertEqual(ex.last, [.init(weight: 80, reps: 8)])
    }

    func testUndoGoesBackAcrossExercises() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 80, reps: 8, at: start)
        w.logSet(weight: 77.5, reps: 8, at: start)
        XCTAssertEqual(w.current?.exercise, "ohp")
        w.undoLastSet()
        XCTAssertEqual(w.current?.exercise, "bench")
        XCTAssertEqual(w.setsDone, 1)
        XCTAssertNil(w.rest)
    }

    func testSkippedExercisesAreLeftOut() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.jump(to: 1)
        w.logSet(weight: 40, reps: 10, at: start)
        w.finish(at: start)
        XCTAssertEqual(w.session.entries.map(\.exercise), ["ohp"])
    }

    func testAnEmptyWorkoutTakesExercisesAsItGoes() {
        var w = Workout(id: "w2", plan: nil, startedAt: start)
        XCTAssertNil(w.current)
        w.add(exercise: "squat")
        w.logSet(weight: 100, reps: 5, at: start)
        w.logSet(weight: nil, reps: nil, at: start)
        XCTAssertEqual(w.nextWeight, nil)
        w.finish(at: start)
        XCTAssertEqual(w.session.title, "Workout")
        XCTAssertEqual(w.session.entries.first?.sets.count, 2)
    }

    func testDecodesAPlanFromSirisOS() throws {
        let json = """
        {"routine":"r1","day":2,"title":"PPL: Legs","gym":"home","deload":false,"mode":"normal","mode_note":null,
         "exercises":[{"exercise":"squat","sets":3,"reps":"5","rest_s":180,"note":"","group":null,"progression":"linear",
           "percents":[],"name":"Back Squat","kind":"weight","equipment":"barbell","last":null,
           "suggest":{"weight":120.0,"reps":5,"why":"Add 2.5 kg.","last_note":null},"warmups":[],"best_e1rm":140.0}]}
        """
        let plan = try JSONDecoder().decode(GymPlan.self, from: Data(json.utf8))
        XCTAssertEqual(plan.exercises.first?.name, "Back Squat")
        XCTAssertEqual(plan.exercises.first?.weight(forSet: 2), 120)
        XCTAssertEqual(plan.exercises.first?.targetReps, 5)
    }

    /// 0.12.6: the rest screen shows the next exercise, and the set with its weight and reps.
    func testUpNextAfterASet() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 80, reps: 8, at: start)
        XCTAssertEqual(w.upNext(unit: "kg"), UpNext(exercise: "Bench Press", set: "Set 2 of 2 · 77.5 kg × 6"))
        w.logSet(weight: 77.5, reps: 7, at: start.addingTimeInterval(200))
        XCTAssertEqual(w.upNext(unit: "kg"), UpNext(exercise: "Overhead Press", set: "Set 1 of 1 · 40 kg × 8"))
        w.logSet(weight: 40, reps: 10, at: start.addingTimeInterval(400))
        XCTAssertEqual(w.upNext(unit: "kg")?.set, "Set 2 · 40 kg × 8", "an extra set: no 'of'")
    }

    /// 0.12.4: a rest skipped on the Watch is a change the iPhone passes on, not one it overwrites.
    func testSkippingARestCountsAsAChange() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 80, reps: 8, at: start)
        let before = w.edits ?? 0
        w.skipRest()
        XCTAssertNil(w.rest)
        XCTAssertEqual(w.edits, before + 1)
        w.skipRest()
        XCTAssertEqual(w.edits, before + 1, "nothing to skip: no change")
        XCTAssertNil(ActiveBridge.rest(from: w, now: start), "SirisOS is sent no rest")
    }

    func testMovingOnDuringARestCountsAsAChange() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 80, reps: 8, at: start)
        let before = w.edits ?? 0
        w.jump(to: 1)
        XCTAssertNil(w.rest)
        XCTAssertEqual(w.edits, before + 1)
    }
}

final class GymFormatTests: XCTestCase {
    func testWeights() {
        XCTAssertEqual(GymFormat.weight(80, unit: "kg"), "80 kg")
        XCTAssertEqual(GymFormat.weight(77.5, unit: "kg"), "77.5 kg")
        XCTAssertEqual(GymFormat.weight(nil, unit: "kg"), "Bodyweight")
    }

    func testPlanLine() {
        let bench = PlanExercise(exercise: "bench", name: "Bench", sets: 3, reps: "6-8", rest_s: 120, suggest: .init(weight: 80, reps: 8))
        XCTAssertEqual(GymFormat.plan(bench, unit: "kg"), "3 × 8 at 80 kg")
        let pullup = PlanExercise(exercise: "pullup", name: "Pull-up", sets: 3, reps: "5-8", rest_s: 90)
        XCTAssertEqual(GymFormat.plan(pullup, unit: "kg"), "3 × 5-8")
        let plank = PlanExercise(exercise: "plank", name: "Plank", sets: 3, reps: "30-60", rest_s: 60, suggest: .init(reps: 60, seconds: 45))
        XCTAssertEqual(GymFormat.plan(plank, unit: "kg"), "3 × 45 s")
    }
}
