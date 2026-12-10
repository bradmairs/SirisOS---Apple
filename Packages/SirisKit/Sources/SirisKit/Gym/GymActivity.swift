import Foundation

/// 0.11.0: SirisGym on the Lock Screen and in the Dynamic Island (a Live Activity).
///
/// What it shows comes from the workout in progress on SirisOS: the exercise you're on, the set, its weight and reps,
/// and the rest counting down. Its buttons tick that set, or change its weight, through the same workout, so the
/// Watch and SirisOS follow. The ActivityKit side is in the app; this is the part that can be tested.
public struct GymActivityState: Codable, Hashable, Sendable {
    public var exercise: String
    /// 1-based: the set you're about to do.
    public var set: Int
    public var sets: Int
    public var weight: Double?
    public var reps: Int?
    public var unit: String
    public var restUntil: Date?
    /// What comes after the rest ("Bench Press, set 3").
    public var restNext: String?
    public var done: Int
    public var total: Int
    /// Every planned set is ticked.
    public var allDone: Bool

    public init(exercise: String, set: Int, sets: Int, weight: Double?, reps: Int?, unit: String, restUntil: Date? = nil,
                restNext: String? = nil, done: Int, total: Int, allDone: Bool = false) {
        self.exercise = exercise; self.set = set; self.sets = sets; self.weight = weight; self.reps = reps; self.unit = unit
        self.restUntil = restUntil; self.restNext = restNext; self.done = done; self.total = total; self.allDone = allDone
    }

    /// "80 kg × 8", "Bodyweight × 12", "× 10".
    public var target: String {
        let w = weight.map { $0 == 0 ? "Bodyweight" : "\(GymActivity.number($0)) \(unit)" }
        switch (w, reps) {
        case let (w?, r?): return "\(w) × \(r)"
        case let (w?, nil): return w
        case let (nil, r?): return "× \(r)"
        default: return ""
        }
    }
}

public enum GymActivity {
    /// How much the weight buttons change it by.
    public static func step(unit: String) -> Double { unit == "lb" ? 5 : 2.5 }

    /// The Live Activity's state for the workout in progress, or nil when there's none.
    public static func state(_ doc: ActiveWorkout, unit: String, now: Date = Date()) -> GymActivityState? {
        guard let workout = ActiveBridge.workout(from: doc, now: now), !workout.exercises.isEmpty else { return nil }
        let total = workout.exercises.reduce(0) { $0 + $1.sets }
        let done = workout.entries.reduce(0) { $0 + $1.sets.count }
        let current = workout.current
        let allDone = done >= total && workout.exercises.indices.allSatisfy { (workout.entries[safe: $0]?.sets.count ?? 0) >= workout.exercises[$0].sets }
        return GymActivityState(exercise: current?.name ?? "Workout", set: min(workout.setsDone + 1, current?.sets ?? 1),
                                sets: current?.sets ?? 0, weight: allDone ? nil : workout.nextWeight, reps: allDone ? nil : workout.nextReps,
                                unit: unit, restUntil: workout.rest?.until, restNext: workout.rest?.next, done: done, total: total, allDone: allDone)
    }

    /// The workout with the next set ticked (at the weight and reps shown), and the rest that follows it.
    /// Nil when there's nothing left to tick.
    public static func tick(_ doc: ActiveWorkout, now: Date = Date()) -> (session: JSONValue, rest: JSONValue?)? {
        guard let session = doc.session, var workout = ActiveBridge.workout(from: doc, now: now),
              let state = state(doc, unit: "kg", now: now), !state.allDone else { return nil }
        workout.logSet(weight: workout.nextWeight, reps: workout.nextReps, at: now)
        return (ActiveBridge.apply(workout.entries, to: session, untick: false), ActiveBridge.rest(from: workout, now: now))
    }

    /// The workout with the next set's weight changed by `by` (never below zero). The rest carries on.
    public static func changeWeight(_ doc: ActiveWorkout, by: Double, now: Date = Date()) -> JSONValue? {
        guard let session = doc.session, var workout = ActiveBridge.workout(from: doc, now: now),
              let state = state(doc, unit: "kg", now: now), !state.allDone else { return nil }
        workout.setNext(weight: max(0, (workout.nextWeight ?? 0) + by), reps: workout.nextReps)
        return ActiveBridge.apply(workout.entries, to: session, untick: false)
    }

    static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}
