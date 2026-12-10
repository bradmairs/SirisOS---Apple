import Foundation

/// A workout in progress on the Watch: where you are, what's logged, and the rest timer.
///
/// Pure logic with no HealthKit or UI, so it's tested on its own. The Watch app drives it and
/// keeps the heart rate in a HealthKit workout alongside.
public struct Workout: Codable, Sendable, Equatable {
    public struct Rest: Codable, Sendable, Equatable {
        public var until: Date
        public var next: String
    }

    public let id: String
    public let plan: GymPlan?
    public let startedAt: Date
    public private(set) var entries: [EntryLog]
    public private(set) var exerciseIndex: Int = 0
    public private(set) var rest: Rest?
    public private(set) var endedAt: Date?
    /// How many times it's been changed on the Watch itself (0.5.0): a set ticked or undone. The iPhone uses it to
    /// tell a change made here from this Watch repeating what it was sent.
    public private(set) var edits: Int?

    /// Start from a plan, or empty (exercises are added as you go).
    public init(id: String = UUID().uuidString.lowercased(), plan: GymPlan?, startedAt: Date) {
        self.id = id
        self.plan = plan
        self.startedAt = startedAt
        self.entries = (plan?.exercises ?? []).map { EntryLog(exercise: $0.exercise, group: $0.group) }
    }

    /// The workout as the iPhone sends it (0.5.0): started on the phone, or changed there.
    public init(id: String, plan: GymPlan?, startedAt: Date, entries: [EntryLog], rest: Rest?) {
        self.id = id
        self.plan = plan
        self.startedAt = startedAt
        self.entries = entries
        self.rest = rest
        self.exerciseIndex = Self.firstUnfinished(plan?.exercises ?? [], entries)
    }

    private static func firstUnfinished(_ exercises: [PlanExercise], _ entries: [EntryLog]) -> Int {
        exercises.indices.first { (entries[safe: $0]?.sets.count ?? 0) < exercises[$0].sets } ?? max(exercises.count - 1, 0)
    }

    /// Take the iPhone's copy of this workout, staying on the exercise you're on if it's still there and has sets left.
    public func adopting(_ remote: Workout) -> Workout {
        var out = remote
        out.edits = edits
        if remote.id == id, let here = current?.exercise,
           let i = remote.exercises.firstIndex(where: { $0.exercise == here }),
           (remote.entries[safe: i]?.sets.count ?? 0) < remote.exercises[i].sets {
            out.exerciseIndex = i
        }
        return out
    }

    public var exercises: [PlanExercise] { plan?.exercises ?? [] }
    public var current: PlanExercise? { exercises.indices.contains(exerciseIndex) ? exercises[exerciseIndex] : nil }
    public var setsDone: Int { entries.indices.contains(exerciseIndex) ? entries[exerciseIndex].sets.count : 0 }
    public var isFinished: Bool { endedAt != nil }

    /// What to put on the bar for the next set of the current exercise: the same number the iPhone shows (0.6.0),
    /// last session's set first, then the set just done.
    /// 0.8.0: the phone's own numbers for that set come first, when it sent them.
    public var nextWeight: Double? {
        if let next = entries[safe: exerciseIndex]?.next, next.weight != nil || next.typed { return next.weight }
        return current?.startWeight(forSet: setsDone) ?? entries[safe: exerciseIndex]?.sets.last?.weight
    }
    public var nextReps: Int {
        if let reps = entries[safe: exerciseIndex]?.next?.reps { return reps }
        return current?.startReps(forSet: setsDone) ?? entries[safe: exerciseIndex]?.sets.last?.reps ?? 10
    }

    /// 0.8.0: the numbers for the next set were changed on the Watch before it was done: they go into that set on the
    /// phone too. Nothing changes if they're what it already has.
    public mutating func setNext(weight: Double?, reps: Int?) {
        guard !isFinished, entries.indices.contains(exerciseIndex) else { return }
        let next = NextSet(weight: weight, reps: reps, typed: true)
        guard entries[exerciseIndex].next != next else { return }
        entries[exerciseIndex].next = next
        edits = (edits ?? 0) + 1
    }

    /// Tick a set done. Starts the rest unless that was the last set of the last exercise.
    public mutating func logSet(weight: Double?, reps: Int?, at time: Date) {
        guard !isFinished, entries.indices.contains(exerciseIndex) else { return }
        let done = exercises[safe: exerciseIndex]
        entries[exerciseIndex].sets.append(SetLog(reps: reps, weight: weight, at: GymTime.stamp(time)))
        entries[exerciseIndex].next = nil  // that set's done: the phone sends the one after
        edits = (edits ?? 0) + 1
        if setsDone >= (done?.sets ?? Int.max) {
            guard exerciseIndex + 1 < exercises.count else {
                rest = nil  // the last set of the workout: nothing to rest for
                return
            }
            exerciseIndex += 1
        }
        let seconds = done?.rest_s ?? 90
        rest = Rest(until: time.addingTimeInterval(TimeInterval(seconds)), next: current.map { "\($0.name), set \(setsDone + 1)" } ?? "")
    }

    /// Undo the last set ticked on the current exercise (or the one before, if this one has none yet).
    public mutating func undoLastSet() {
        guard !isFinished else { return }
        if setsDone == 0, exerciseIndex > 0 { exerciseIndex -= 1 }
        if entries.indices.contains(exerciseIndex), !entries[exerciseIndex].sets.isEmpty {
            entries[exerciseIndex].sets.removeLast()
            edits = (edits ?? 0) + 1
        }
        rest = nil
    }

    public mutating func skipRest() { endRest() }

    /// Move to another exercise in the plan (say, the rack's busy).
    public mutating func jump(to index: Int) {
        guard exercises.indices.contains(index) else { return }
        exerciseIndex = index
        endRest()
    }

    /// 0.12.4: ending a rest early counts as a change, so the iPhone passes it on to SirisOS. Before, it didn't, and
    /// the iPhone sent the rest straight back: skip on the Watch and the timer carried on, there and on the phone.
    private mutating func endRest() {
        guard rest != nil else { return }
        rest = nil
        edits = (edits ?? 0) + 1
    }

    /// Add an exercise to an empty workout (or one not in the plan) and make it current.
    public mutating func add(exercise id: String) {
        entries.append(EntryLog(exercise: id))
        exerciseIndex = entries.count - 1
    }

    public mutating func finish(at time: Date) {
        endedAt = time
        rest = nil
    }

    /// The workout to send to SirisOS: only exercises with a set done.
    public var session: GymSession {
        GymSession(id: id, title: plan?.title ?? "Workout", started_at: GymTime.stamp(startedAt),
                   ended_at: endedAt.map(GymTime.stamp), routine_id: plan?.routine, day: plan?.day, gym: plan?.gym,
                   entries: entries.filter { !$0.sets.isEmpty }.map { var e = $0; e.next = nil; return e })
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// 0.12.6: what comes after the rest, for the Watch's rest screen: the exercise, then the set with its weight and reps.
public struct UpNext: Equatable, Sendable {
    public let exercise: String
    /// "Set 2 of 3 · 24 kg × 10", "Set 1 of 3 · Bodyweight × 12".
    public let set: String

    public init(exercise: String, set: String) { self.exercise = exercise; self.set = set }
}

extension Workout {
    public func upNext(unit: String) -> UpNext? {
        guard !isFinished, let ex = current else { return nil }
        let number = setsDone + 1
        let of = ex.sets >= number ? "Set \(number) of \(ex.sets)" : "Set \(number)"
        let weight = nextWeight.map { $0 == 0 ? "Bodyweight" : "\(GymFormat.number($0)) \(unit)" }
        let target = weight.map { "\($0) × \(nextReps)" } ?? "× \(nextReps)"
        return UpNext(exercise: ex.name, set: "\(of) · \(target)")
    }
}
