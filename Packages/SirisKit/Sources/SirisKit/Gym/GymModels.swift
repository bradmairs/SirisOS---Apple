import Foundation

/// SirisGym's shapes, as SirisOS's /api/v1/gym sends and takes them. Only what the apps use is decoded.

public struct GymOverview: Decodable, Sendable {
    public struct Settings: Decodable, Sendable {
        public var unit: String
        public var increment: Double?
        public var rest_s: Int?
    }

    public struct Active: Decodable, Sendable {
        public var routine: String
        public var next_day: Int
    }

    public struct RoutineSummary: Decodable, Sendable, Identifiable {
        public struct Day: Decodable, Sendable { public var name: String }
        public var id: String
        public var name: String
        public var days: [Day]
        public var active: Bool
    }

    public struct Recent: Decodable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var started_at: String
    }

    public var settings: Settings
    public var active: Active?
    public var routines: [RoutineSummary]
    public var recent: [Recent]
    public var streak_weeks: Int?
}

/// What to lift for one exercise today (GET /api/v1/gym/plan).
public struct PlanExercise: Codable, Sendable, Equatable, Identifiable {
    public struct Suggestion: Codable, Sendable, Equatable {
        public var weight: Double?
        public var reps: Int?
        public var seconds: Int?
        public var per_set: [Double]?
        public var why: String?

        public init(weight: Double? = nil, reps: Int? = nil, seconds: Int? = nil, per_set: [Double]? = nil, why: String? = nil) {
            self.weight = weight
            self.reps = reps
            self.seconds = seconds
            self.per_set = per_set
            self.why = why
        }
    }

    public var exercise: String
    public var name: String
    public var sets: Int
    public var reps: String
    public var rest_s: Int
    public var kind: String?
    public var group: String?
    public var suggest: Suggestion?
    public var cues: String?
    /// Last session's working sets (0.6.0): the iPhone starts each set from these, so the Watch does too.
    public var last: [LastSet]?

    /// One set from last time: only what the starting numbers need, so any other field the server adds is fine.
    public struct LastSet: Codable, Sendable, Equatable {
        public var weight: Double?
        public var reps: Int?
        public init(weight: Double? = nil, reps: Int? = nil) {
            self.weight = weight
            self.reps = reps
        }
    }

    public var id: String { exercise }

    public init(exercise: String, name: String, sets: Int, reps: String, rest_s: Int, kind: String? = "weight",
                group: String? = nil, suggest: Suggestion? = nil, cues: String? = nil, last: [LastSet]? = nil) {
        self.exercise = exercise
        self.name = name
        self.sets = sets
        self.reps = reps
        self.rest_s = rest_s
        self.kind = kind
        self.group = group
        self.suggest = suggest
        self.cues = cues
        self.last = last
    }

    /// The weight for set `index` (0-based): its own when the plan gives one per set.
    public func weight(forSet index: Int) -> Double? {
        if let per = suggest?.per_set, index < per.count { return per[index] }
        return suggest?.weight
    }

    /// The weight set `index` starts at, as the iPhone shows it (SirisOS's GymShared.startWorkout): last session's
    /// same set, else the suggestion, else last session's last set.
    public func startWeight(forSet index: Int) -> Double? {
        last?[safe: index]?.weight ?? weight(forSet: index) ?? last?.last?.weight
    }

    /// The reps set `index` starts at, as the iPhone shows them: last session's same set, else the bottom of the range.
    public func startReps(forSet index: Int) -> Int {
        if let r = last?[safe: index]?.reps { return r }
        return reps.split(separator: "-").first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? suggest?.reps ?? 10
    }

    /// The reps to aim for: the suggestion, else the top of the plan's range.
    public var targetReps: Int {
        if let r = suggest?.reps { return r }
        let top = reps.split(separator: "-").last.flatMap { Int($0) }
        return top ?? 10
    }
}

public struct GymPlan: Codable, Sendable, Equatable {
    public var routine: String
    public var day: Int
    public var title: String
    public var gym: String?
    public var exercises: [PlanExercise]
    public var mode_note: String?

    public init(routine: String, day: Int, title: String, gym: String? = nil, exercises: [PlanExercise], mode_note: String? = nil) {
        self.routine = routine
        self.day = day
        self.title = title
        self.gym = gym
        self.exercises = exercises
        self.mode_note = mode_note
    }
}

/// One set as logged (SirisOS gym store.SetLog).
public struct SetLog: Codable, Sendable, Equatable {
    public var reps: Int?
    public var weight: Double?
    public var seconds: Int?
    public var done: Bool
    public var type: String
    public var at: String?

    public init(reps: Int? = nil, weight: Double? = nil, seconds: Int? = nil, done: Bool = true, type: String = "normal", at: String? = nil) {
        self.reps = reps
        self.weight = weight
        self.seconds = seconds
        self.done = done
        self.type = type
        self.at = at
    }
}

public struct EntryLog: Codable, Sendable, Equatable {
    public var exercise: String
    public var sets: [SetLog]
    public var group: String?
    /// 0.8.0: the next set still to do, with the numbers waiting in it (typed on the phone, or its faint ones), so the
    /// Watch starts it at the same numbers, and a change on the Watch goes into that set on the phone. Not sent to SirisOS.
    public var next: NextSet?

    public init(exercise: String, sets: [SetLog] = [], group: String? = nil, next: NextSet? = nil) {
        self.exercise = exercise
        self.sets = sets
        self.group = group
        self.next = next
    }
}

/// The numbers waiting in a set not done yet (0.8.0). `typed` is true when someone typed them (on the phone, or turned
/// them on the Watch); false when they're the faint ones the phone shows.
public struct NextSet: Codable, Sendable, Equatable {
    public var weight: Double?
    public var reps: Int?
    public var typed: Bool

    public init(weight: Double? = nil, reps: Int? = nil, typed: Bool = false) {
        self.weight = weight
        self.reps = reps
        self.typed = typed
    }
}

/// A finished workout, as POST /api/v1/gym/sessions takes it. Sending the same id again replaces it,
/// so a workout sent twice (say, after a dropped connection) is never counted twice.
public struct GymSession: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var started_at: String
    public var ended_at: String?
    public var routine_id: String?
    public var day: Int?
    public var gym: String?
    public var entries: [EntryLog]

    public init(id: String, title: String, started_at: String, ended_at: String?, routine_id: String?, day: Int?, gym: String?, entries: [EntryLog]) {
        self.id = id
        self.title = title
        self.started_at = started_at
        self.ended_at = ended_at
        self.routine_id = routine_id
        self.day = day
        self.gym = gym
        self.entries = entries
    }
}

public struct SavedSession: Decodable, Sendable {
    public var ai_pending: Bool?
}

public enum GymTime {
    /// ISO 8601 with "Z", as SirisOS expects from the phone.
    public static func stamp(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    /// Back from a stamp. The web app's have milliseconds ("…07:00:00.123Z"), the Watch's don't.
    public static func date(_ stamp: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: stamp) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: stamp)
    }
}

public enum GymFormat {
    /// "80 kg", "77.5 kg", "Bodyweight" when there's no weight.
    public static func weight(_ value: Double?, unit: String) -> String {
        guard let value, value > 0 else { return "Bodyweight" }
        return "\(String(format: "%g", value)) \(unit)"
    }

    /// "80", "77.5": a weight with no unit.
    public static func number(_ value: Double) -> String { String(format: "%g", value) }

    /// "2 × 8 at 80 kg": what a planned exercise asks for.
    public static func plan(_ ex: PlanExercise, unit: String) -> String {
        if let seconds = ex.suggest?.seconds { return "\(ex.sets) × \(seconds) s" }
        let reps = ex.suggest?.reps.map(String.init) ?? ex.reps
        guard let w = ex.weight(forSet: 0), w > 0 else { return "\(ex.sets) × \(reps)" }
        return "\(ex.sets) × \(reps) at \(weight(w, unit: unit))"
    }
}
