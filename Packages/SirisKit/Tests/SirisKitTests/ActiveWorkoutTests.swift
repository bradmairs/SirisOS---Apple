import XCTest
@testable import SirisKit

final class ActiveWorkoutTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_796_626_800)
    private var plan: GymPlan {
        GymPlan(routine: "r1", day: 0, title: "PPL: Push", gym: "home", exercises: [
            PlanExercise(exercise: "bench", name: "Bench Press", sets: 3, reps: "6-8", rest_s: 120, suggest: .init(weight: 60, reps: 8)),
            PlanExercise(exercise: "ohp", name: "Overhead Press", sets: 2, reps: "8-10", rest_s: 90, suggest: .init(weight: 40, reps: 10)),
        ])
    }
    /// The plan as SirisOS sends it, with what the Watch doesn't decode: warm-ups and last time.
    private var planJSON: JSONValue {
        var p = try! JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(plan))
        var exercises = p["exercises"]!.array!
        exercises[0]["warmups"] = .array([.object(["weight": .number(30), "reps": .number(10)])])
        exercises[0]["last"] = .array([.object(["weight": .number(57.5), "reps": .number(8)])])
        p["exercises"] = .array(exercises)
        return p
    }

    private func sets(_ session: JSONValue, _ entry: Int) -> [JSONValue] { session["entries"]!.array![entry]["sets"]!.array! }

    func testAWatchWorkoutBecomesTheWebAppsWithEverySetWaiting() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 60, reps: 8, at: start.addingTimeInterval(120))
        let s = ActiveBridge.session(from: w, plan: planJSON)
        XCTAssertEqual(s["id"]?.string, "w1")
        XCTAssertEqual(s["title"]?.string, "PPL: Push")
        XCTAssertEqual(s["routine_id"]?.string, "r1")
        let bench = sets(s, 0)
        XCTAssertEqual(bench.map { $0["type"]?.string }, ["warmup", "normal", "normal", "normal"])
        XCTAssertEqual(bench.map { $0["done"]?.bool }, [false, true, false, false])  // the warm-up stays the phone's
        XCTAssertEqual(bench[1]["weight"]?.double, 60)
        XCTAssertEqual(bench[1]["hint"]?["weight"]?.double, 57.5)  // last time, shown faintly
        XCTAssertEqual(bench[2]["hint"]?["weight"]?.double, 60)    // then the suggestion
        XCTAssertEqual(sets(s, 1).count, 2)
    }

    func testSetsFromTheWatchTickTheNextWaitingOnesAndUndoUnticks() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        var s = ActiveBridge.session(from: w, plan: planJSON)
        // Ticked on the phone first: the second working set, at a weight typed there.
        var entries = s["entries"]!.array!
        var bench = entries[0]["sets"]!.array!
        bench[2]["done"] = .bool(true); bench[2]["weight"] = .number(62.5); bench[2]["reps"] = .number(7)
        entries[0]["sets"] = .array(bench)
        s["entries"] = .array(entries)
        // The Watch hears of it, then logs one more.
        w = w.adopting(ActiveBridge.workout(from: ActiveWorkout(session: s, plan: planJSON, rest: nil, rev: 2, by: "web", ended: nil))!)
        XCTAssertEqual(w.entries[0].sets.map(\.weight), [62.5])
        w.logSet(weight: 65, reps: 6, at: start.addingTimeInterval(300))
        s = ActiveBridge.apply(w.entries, to: s, untick: true)
        XCTAssertEqual(sets(s, 0).map { $0["done"]?.bool }, [false, true, true, false])
        XCTAssertEqual(sets(s, 0)[2]["weight"]?.double, 62.5)  // the phone's stays as typed
        XCTAssertEqual(sets(s, 0)[1]["weight"]?.double, 65)
        // Undone on the Watch: the last ticked one is unticked. A repeat that isn't a change never unticks.
        w.undoLastSet()
        XCTAssertEqual(sets(ActiveBridge.apply(w.entries, to: s, untick: false), 0).filter { $0["done"]?.bool == true }.count, 2)
        s = ActiveBridge.apply(w.entries, to: s, untick: true)
        XCTAssertEqual(sets(s, 0).map { $0["done"]?.bool }, [false, true, false, false])
    }

    func testMoreSetsThanPlannedAndAnExerciseTheWebDoesntHaveAreAdded() {
        let w = Workout(id: "w1", plan: plan, startedAt: start)
        let s = ActiveBridge.session(from: w, plan: nil)
        let logged = [EntryLog(exercise: "ohp", sets: (0..<3).map { _ in SetLog(reps: 10, weight: 40) }),
                      EntryLog(exercise: "curl", sets: [SetLog(reps: 12, weight: 15)])]
        let out = ActiveBridge.apply(logged, to: s, untick: false)
        XCTAssertEqual(sets(out, 1).count, 3)
        XCTAssertEqual(out["entries"]!.array!.count, 3)
        XCTAssertEqual(out["entries"]!.array![2]["exercise"]?.string, "curl")
    }

    func testTheWebAppsWorkoutAsTheWatchShowsIt() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 60, reps: 8, at: start.addingTimeInterval(60))
        var s = ActiveBridge.session(from: w, plan: planJSON)
        // On the phone: an exercise added, and a set added to the press.
        var entries = s["entries"]!.array!
        var press = entries[1]["sets"]!.array!
        press.append(.object(["weight": .null, "reps": .null, "done": .bool(false), "type": .string("normal")]))
        entries[1]["sets"] = .array(press)
        entries.append(.object(["exercise": .string("cable-fly"), "sets": .array([.object(["done": .bool(false), "type": .string("normal"),
                                                                                           "hint": .object(["weight": .number(20), "reps": .number(12)])])])]))
        s["entries"] = .array(entries)
        let until = start.addingTimeInterval(400)
        let rest: JSONValue = .object(["until": .number(until.timeIntervalSince1970 * 1000), "total": .number(120), "next": .string("Bench Press, set 2"), "session": .string("w1")])
        let remote = ActiveBridge.workout(from: ActiveWorkout(session: s, plan: planJSON, rest: rest, rev: 3, by: "web", ended: nil), now: start.addingTimeInterval(300))!
        XCTAssertEqual(remote.exercises.map(\.name), ["Bench Press", "Overhead Press", "Cable Fly"])
        XCTAssertEqual(remote.exercises.map(\.sets), [3, 3, 1])
        XCTAssertEqual(remote.exercises[2].suggest?.weight, 20)
        XCTAssertEqual(remote.entries[0].sets.count, 1)
        XCTAssertEqual(remote.exerciseIndex, 0)
        XCTAssertEqual(remote.rest?.until, until)
        XCTAssertFalse(ActiveBridge.same(w, remote))
        let adopted = w.adopting(remote)
        XCTAssertEqual(adopted.edits, 1)  // the Watch's own count carries on
        XCTAssertTrue(ActiveBridge.same(adopted, remote))
        // A correction to a saved workout is never a live one.
        s["editing"] = .bool(true)
        XCTAssertNil(ActiveBridge.workout(from: ActiveWorkout(session: s, plan: nil, rest: nil, rev: 4, by: "web", ended: nil)))
    }

    func testFinishingKeepsOnlyTickedSetsAndDropsHints() {
        var w = Workout(id: "w1", plan: plan, startedAt: start)
        w.logSet(weight: 60, reps: 8, at: start.addingTimeInterval(60))
        let done = ActiveBridge.finished(ActiveBridge.session(from: w, plan: planJSON), endedAt: "2026-12-07T08:00:00Z")
        XCTAssertEqual(done["ended_at"]?.string, "2026-12-07T08:00:00Z")
        XCTAssertEqual(done["entries"]!.array!.count, 1)
        XCTAssertEqual(sets(done, 0).count, 1)
        XCTAssertNil(sets(done, 0)[0]["hint"])
        // It's what POST /api/v1/gym/sessions takes: whole numbers stay whole.
        let text = String(decoding: try! JSONEncoder().encode(done), as: UTF8.self)
        XCTAssertTrue(text.contains("\"reps\":8"))
        XCTAssertTrue(text.contains("\"day\":0"))
    }

    func testLiveCaloriesAndHowItEnded() {
        var feed = LiveWorkoutFeed()
        let w = Workout(id: "w1", plan: plan, startedAt: start)
        feed.receive(WatchMessage.live(w, heartRate: 120, energy: 12.5, at: start))
        XCTAssertEqual(feed.energy, 12.5)
        feed.receive(WatchMessage.beat(130, energy: 20, workoutID: "w1", at: start.addingTimeInterval(5)))
        XCTAssertEqual(feed.energy, 20)
        feed.receive(WatchMessage.ended("w1", how: .discarded))
        XCTAssertNil(feed.workout)
        XCTAssertNil(feed.ended)  // a discarded workout has no summary
        XCTAssertEqual(feed.endedHow, "discarded")
    }

    func testStampsWithAndWithoutMilliseconds() {
        XCTAssertEqual(GymTime.date("2026-12-07T07:00:00Z"), GymTime.date("2026-12-07T07:00:00.000Z"))
        XCTAssertNotNil(GymTime.date("2026-12-07T07:00:00.123Z"))
    }

    /// 0.8.0: numbers waiting in the next set go both ways, without ticking it.
    func testTheNextSetsNumbersGoBothWays() {
        var s = ActiveBridge.session(from: Workout(id: "w1", plan: plan, startedAt: start), plan: planJSON)
        // Typed on the phone in the first working set (not ticked): the Watch starts there.
        var entries = s["entries"]!.array!
        var bench = entries[0]["sets"]!.array!
        bench[1]["weight"] = .number(62.5)
        entries[0]["sets"] = .array(bench)
        s["entries"] = .array(entries)
        var w = Workout(id: "w1", plan: plan, startedAt: start)
            .adopting(ActiveBridge.workout(from: ActiveWorkout(session: s, plan: planJSON, rest: nil, rev: 2, by: "web", ended: nil))!)
        XCTAssertEqual(w.nextWeight, 62.5)
        XCTAssertEqual(w.nextReps, 8, "the faint reps, as nothing was typed there")
        // Turned on the Watch: it goes into that set on the phone, still not done.
        w.setNext(weight: 65, reps: 6)
        let edits = w.edits
        w.setNext(weight: 65, reps: 6)
        XCTAssertEqual(w.edits, edits, "the same numbers again aren't a change")
        s = ActiveBridge.apply(w.entries, to: s, untick: true)
        XCTAssertEqual(sets(s, 0)[1]["weight"]?.double, 65)
        XCTAssertEqual(sets(s, 0)[1]["reps"]?.int, 6)
        XCTAssertEqual(sets(s, 0)[1]["done"]?.bool, false)
        // Ticked: the next one is the phone's to say, and nothing of it goes to SirisOS.
        w.logSet(weight: 65, reps: 6, at: start)
        XCTAssertNil(w.entries[0].next)
        XCTAssertNil(w.session.entries.first?.next)
    }
}
