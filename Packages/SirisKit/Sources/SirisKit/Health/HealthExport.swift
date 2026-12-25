import Foundation

/// Apple Health and Fitness, shaped like Health Auto Export's JSON, for `POST /api/v1/health/import/app`
/// (SirisOS 12.24).
///
/// SirisOS sends it the way it sent an export: walks to SirisTrail, the rest to SirisAI. SirisAI already reads this
/// shape (`app/health/auto_export.py`), so the app only has to match it.
/// - Readings go **an hour at a time, dated on the hour.** SirisAI then reads the export as "by hour" and keeps each
///   hour's sum, so sending today again replaces those hours instead of adding them twice.
/// - Heart rate goes as Avg, Min and Max for each hour.
/// - Sleep goes as one segment per stage (Core, Deep, REM, Awake, In Bed).
/// - Workouts go with their distance, energy and heart rate a minute at a time.
public struct HealthExport: Equatable, Sendable {
    public struct Reading: Equatable, Sendable {
        public let date: Date
        public let qty: Double?
        public let avg: Double?
        public let min: Double?
        public let max: Double?

        public static func qty(_ date: Date, _ value: Double) -> Reading { Reading(date: date, qty: value, avg: nil, min: nil, max: nil) }
        public static func range(_ date: Date, avg: Double, min: Double, max: Double) -> Reading {
            Reading(date: date, qty: nil, avg: avg, min: min, max: max)
        }
    }

    public struct Metric: Equatable, Sendable {
        public let name: String
        public let units: String
        public var readings: [Reading]
        public init(name: String, units: String, readings: [Reading]) {
            self.name = name
            self.units = units
            self.readings = readings
        }
    }

    public struct SleepSegment: Equatable, Sendable {
        public let start: Date
        public let end: Date
        public let stage: SleepStage
        public init(start: Date, end: Date, stage: SleepStage) {
            self.start = start
            self.end = end
            self.stage = stage
        }
    }

    /// HealthKit's sleep stages, by `HKCategoryValueSleepAnalysis` raw value, in the words SirisAI reads.
    public enum SleepStage: Int, Sendable {
        case inBed = 0, asleep = 1, awake = 2, core = 3, deep = 4, rem = 5

        public var word: String {
            switch self {
            case .inBed: return "In Bed"
            case .asleep: return "Asleep"
            case .awake: return "Awake"
            case .core: return "Core"
            case .deep: return "Deep"
            case .rem: return "REM"
            }
        }
    }

    public struct Workout: Equatable, Sendable {
        public struct Beat: Equatable, Sendable {
            public let date: Date
            public let avg: Double
            public let max: Double
            public init(date: Date, avg: Double, max: Double) {
                self.date = date
                self.avg = avg
                self.max = max
            }
        }

        public let id: String
        public let name: String
        public let start: Date
        public let end: Date
        public let km: Double?
        public let kcal: Double?
        public let heartRate: [Beat]

        public init(id: String, name: String, start: Date, end: Date, km: Double?, kcal: Double?, heartRate: [Beat]) {
            self.id = id
            self.name = name
            self.start = start
            self.end = end
            self.km = km
            self.kcal = kcal
            self.heartRate = heartRate
        }
    }

    /// 0.15.0: a State of Mind entry (iOS 18): its valence, -1 (very unpleasant) to 1 (very pleasant). SirisAI reads
    /// these as Health Auto Export's `stateOfMind`, for the day's mood and "what's costing your sleep" (SirisAI 4.49).
    public struct Mood: Equatable, Sendable {
        public let start: Date
        public let valence: Double
        public init(start: Date, valence: Double) {
            self.start = start
            self.valence = valence
        }
    }

    public var metrics: [Metric]
    public var sleep: [SleepSegment]
    public var workouts: [Workout]
    public var moods: [Mood]

    public init(metrics: [Metric] = [], sleep: [SleepSegment] = [], workouts: [Workout] = [], moods: [Mood] = []) {
        self.metrics = metrics
        self.sleep = sleep
        self.workouts = workouts
        self.moods = moods
    }

    /// Minutes added up for each hour they started in. One with no length (a brush logged as a moment) counts as a tenth
    /// of a minute, so it still shows it happened.
    public static func minutesByHour(_ spans: [(start: Date, end: Date)], calendar: Calendar = .current) -> [Reading] {
        var byHour: [Date: Double] = [:]
        for span in spans {
            guard let hour = calendar.dateInterval(of: .hour, for: span.start)?.start else { continue }
            byHour[hour, default: 0] += Swift.max(0.1, span.end.timeIntervalSince(span.start) / 60)
        }
        return byHour.keys.sorted().map { .qty($0, byHour[$0]!) }
    }

    public var isEmpty: Bool { metrics.allSatisfy(\.readings.isEmpty) && sleep.isEmpty && workouts.isEmpty && moods.isEmpty }

    /// How many readings, sleep segments, workouts and moods, for the "what was sent" line.
    public var count: Int { metrics.reduce(0) { $0 + $1.readings.count } + sleep.count + workouts.count + moods.count }

    /// The JSON body, with dates as Health Auto Export writes them ("2026-12-06 09:00:00 +1100") in `timeZone`.
    public func json(timeZone: TimeZone = .current) throws -> Data {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.timeZone = timeZone
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        let d = { (date: Date) in format.string(from: date) }
        let round1 = { (v: Double) in (v * 1000).rounded() / 1000 }

        var metricsOut: [[String: Any]] = metrics.filter { !$0.readings.isEmpty }.map { metric in
            let data: [[String: Any]] = metric.readings.map { r in
                var row: [String: Any] = ["date": d(r.date)]
                if let q = r.qty { row["qty"] = round1(q) }
                if let a = r.avg { row["Avg"] = round1(a) }
                if let m = r.min { row["Min"] = round1(m) }
                if let m = r.max { row["Max"] = round1(m) }
                return row
            }
            return ["name": metric.name, "units": metric.units, "data": data]
        }
        if !sleep.isEmpty {
            metricsOut.append(["name": "sleep_analysis", "units": "hr", "data": sleep.map {
                ["startDate": d($0.start), "endDate": d($0.end), "value": $0.stage.word, "source": "SirisOS"]
            }])
        }
        let workoutsOut: [[String: Any]] = workouts.map { w in
            var row: [String: Any] = ["id": w.id, "name": w.name, "start": d(w.start), "end": d(w.end),
                                      "duration": round1(w.end.timeIntervalSince(w.start))]
            if let km = w.km { row["distance"] = ["qty": round1(km), "units": "km"] }
            if let kcal = w.kcal { row["activeEnergyBurned"] = ["qty": round1(kcal), "units": "kcal"] }
            if !w.heartRate.isEmpty {
                row["heartRateData"] = w.heartRate.map { ["date": d($0.date), "Avg": round1($0.avg), "Max": round1($0.max), "units": "bpm"] }
                let avg = w.heartRate.map(\.avg).reduce(0, +) / Double(w.heartRate.count)
                row["avgHeartRate"] = ["qty": round1(avg), "units": "bpm"]
                row["maxHeartRate"] = ["qty": round1(w.heartRate.map(\.max).max() ?? avg), "units": "bpm"]
            }
            return row
        }
        var data: [String: Any] = ["metrics": metricsOut, "workouts": workoutsOut]
        if !moods.isEmpty {
            data["stateOfMind"] = moods.map { ["start": d($0.start), "valence": round1(Swift.max(-1, Swift.min(1, $0.valence)))] }
        }
        let body: [String: Any] = ["data": data]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }
}

/// Which days to send (SirisOS 12.24). Whole days, so sending one again replaces it.
public enum HealthSyncWindow {
    /// The first sync sends a fortnight, so SirisAI's trends and readiness have something to go on.
    public static let firstDays = 14
    /// Never more than this in one go: a long gap is caught up a few syncs at a time.
    public static let mostDays = 31

    /// From the start of the day before the last good sync (late readings from the Watch land there), or `firstDays`
    /// back, to now.
    public static func range(lastSynced: Date?, now: Date, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -(firstDays - 1), to: today)!
        let oldest = calendar.date(byAdding: .day, value: -(mostDays - 1), to: today)!
        var start = first
        if let lastSynced {
            start = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: lastSynced))!
            start = Swift.max(start, oldest)
        }
        return DateInterval(start: Swift.min(start, today), end: Swift.max(now, today))
    }
}

/// 0.19.1: Health history sent again, once, so SirisAI can work out past sleep and readiness again by the new rules
/// (SirisAI 4.52: sleep from the iPhone and the Watch together, as My SETSTRA counts it). Backwards from today, a month
/// at a time (never more than `HealthSyncWindow.mostDays` in one go), down to `days` back.
public enum HealthBackfill {
    public static let days = 120
    /// Bump to send the history again after a change to what's sent, or to what SirisAI keeps of it.
    /// 2 (0.24.0): how many times you woke in the night, for last night's tags.
    public static let round = 2

    /// Whether the server keeps what this round is for, told by its answer to the usual sync. An older one would take the
    /// history and drop the wake-ups, and it's only sent once, so it waits until the server is updated.
    public static func serverIsReady(_ result: HealthImportResult) -> Bool {
        (result.days ?? [:]).values.contains { $0["sleep_wakeups"] != nil }
    }

    /// The next whole days to send, ending where the last one started (today's start for the first), or nil when it's
    /// all been sent.
    public static func next(sentFrom: Date?, now: Date, calendar: Calendar = .current) -> DateInterval? {
        let today = calendar.startOfDay(for: now)
        let oldest = calendar.date(byAdding: .day, value: -(days - 1), to: today)!
        let end = sentFrom.map { calendar.startOfDay(for: $0) } ?? today
        guard end > oldest else { return nil }
        let start = Swift.max(oldest, calendar.date(byAdding: .day, value: -HealthSyncWindow.mostDays, to: end)!)
        return DateInterval(start: start, end: end)
    }
}

/// 0.26.0: every night from before the days `HealthBackfill` sends, back to the first one Apple Health has, once, so the
/// sleep history goes as far back as the Watch recorded. Only the night and what bears on it goes: old workouts stay
/// where they are (sending those would fill SirisTrail with years of old walks).
public enum OldNights {
    /// Months in one sync: each is small, and years of them shouldn't take weeks to go.
    public static let perSync = 3
    /// By Health Auto Export's names: what SirisAI weighs a night by, and what it learns sleep from.
    public static let metrics: Set<String> = [
        "resting_heart_rate", "heart_rate_variability_sdnn", "respiratory_rate", "oxygen_saturation",
        "apple_sleeping_wrist_temperature", "sleeping_breathing_disturbances", "step_count", "active_energy",
        "apple_exercise_time", "time_in_daylight", "dietary_caffeine", "number_of_alcoholic_beverages",
    ]

    /// The next whole days to send, going back from today, or nil when the first night's been sent. It starts from today,
    /// not where the backfill stopped, so a night that `HealthExport.nights` used to get wrong is put right.
    public static func next(sentFrom: Date?, firstNight: Date, now: Date, calendar: Calendar = .current) -> DateInterval? {
        let end = calendar.startOfDay(for: sentFrom ?? now)
        let oldest = calendar.startOfDay(for: firstNight)
        guard end > oldest else { return nil }
        let start = Swift.max(oldest, calendar.date(byAdding: .day, value: -HealthSyncWindow.mostDays, to: end)!)
        return DateInterval(start: start, end: end)
    }
}

extension HealthExport {
    /// Sleep is read from some hours either side of the days being sent, so no night is cut short. 0.26.0: only the sleeps
    /// that ended in those days are kept. Before, an afternoon nap the day before was sent on its own, and SirisAI took it
    /// for all of that day's sleep; and where the history was split into months, a night running over midnight was sent
    /// again as only its first hours.
    ///
    /// Pieces less than `gap` apart are one sleep, as SirisAI counts them. No `until` is up to now.
    public static func nights(_ segments: [SleepSegment], from start: Date, until: Date? = nil, gap: TimeInterval = 2 * 3600) -> [SleepSegment] {
        var out: [SleepSegment] = []
        var sleep: [SleepSegment] = []
        var end = Date.distantPast
        func keep() {
            if !sleep.isEmpty, end > start, end <= (until ?? .distantFuture) { out += sleep }
            sleep = []
            end = .distantPast
        }
        for s in segments.sorted(by: { $0.start < $1.start }) {
            if !sleep.isEmpty, s.start > end.addingTimeInterval(gap) { keep() }
            sleep.append(s)
            end = Swift.max(end, s.end)
        }
        keep()
        return out
    }
}

/// What SirisOS said about a Health import.
public struct HealthImportResult: Decodable, Equatable, Sendable {
    public let ok: Bool
    public let days: [String: [String: Double]]?
    public let ignored: [String]?

    /// "3 days (2026-12-04 to 2026-12-06)".
    public var summary: String {
        let keys = (days ?? [:]).keys.sorted()
        guard let first = keys.first, let last = keys.last else { return "nothing new" }
        return keys.count == 1 ? "1 day (\(first))" : "\(keys.count) days (\(first) to \(last))"
    }
}
