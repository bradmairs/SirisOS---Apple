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

    /// Start from a plan, or empty (exercises are added as you go).
    public init(id: String = UUID().uuidString.lowercased(), plan: GymPlan?, startedAt: Date) {
        self.id = id
        self.plan = plan
        self.startedAt = startedAt
        self.entries = (plan?.exercises ?? []).map { EntryLog(exercise: $0.exercise, group: $0.group) }
    }

    public var exercises: [PlanExercise] { plan?.exercises ?? [] }
    public var current: PlanExercise? { exercises.indices.contains(exerciseIndex) ? exercises[exerciseIndex] : nil }
    public var setsDone: Int { entries.indices.contains(exerciseIndex) ? entries[exerciseIndex].sets.count : 0 }
    public var isFinished: Bool { endedAt != nil }

    /// What to put on the bar for the next set of the current exercise.
    public var nextWeight: Double? { current?.weight(forSet: setsDone) ?? entries[safe: exerciseIndex]?.sets.last?.weight }
    public var nextReps: Int { current?.targetReps ?? entries[safe: exerciseIndex]?.sets.last?.reps ?? 10 }

    /// Tick a set done. Starts the rest unless that was the last set of the last exercise.
    public mutating func logSet(weight: Double?, reps: Int?, at time: Date) {
        guard !isFinished, entries.indices.contains(exerciseIndex) else { return }
        let done = exercises[safe: exerciseIndex]
        entries[exerciseIndex].sets.append(SetLog(reps: reps, weight: weight, at: GymTime.stamp(time)))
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
        }
        rest = nil
    }

    public mutating func skipRest() { rest = nil }

    /// Move to another exercise in the plan (say, the rack's busy).
    public mutating func jump(to index: Int) {
        guard exercises.indices.contains(index) else { return }
        exerciseIndex = index
        rest = nil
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
                   entries: entries.filter { !$0.sets.isEmpty })
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
