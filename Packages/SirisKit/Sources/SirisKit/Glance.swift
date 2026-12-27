import Foundation

/// 0.18.0: what the Home Screen and Lock Screen widgets show, from SirisOS's glance (`GET /api/v1/glance/app`,
/// SirisOS 12.49). Every part can be missing: the server leaves out what it couldn't get in time.
public struct Glance: Codable, Equatable, Sendable {
    public struct Tasks: Codable, Equatable, Sendable {
        public var count: Int
        public var next: String?

        public init(count: Int, next: String?) {
            self.count = count
            self.next = next
        }
    }

    public struct Event: Codable, Equatable, Sendable {
        public var title: String?
        public var start: String

        public init(title: String?, start: String) {
            self.title = title
            self.start = start
        }
    }

    public struct Readiness: Codable, Equatable, Sendable {
        public var score: Double?
        public var band: String?

        public init(score: Double?, band: String?) {
            self.score = score
            self.band = band
        }
    }

    public struct Gym: Codable, Equatable, Sendable {
        public var next: String
        public var trainedToday: Bool

        enum CodingKeys: String, CodingKey { case next, trainedToday = "trained_today" }

        public init(next: String, trainedToday: Bool) {
            self.next = next
            self.trainedToday = trainedToday
        }
    }

    public struct Habits: Codable, Equatable, Sendable {
        public var done: Int
        public var of: Int
        public var left: [String]

        public init(done: Int, of: Int, left: [String]) {
            self.done = done
            self.of = of
            self.left = left
        }
    }

    public struct Renewal: Codable, Equatable, Sendable {
        public var name: String
        public var daysLeft: Int

        enum CodingKeys: String, CodingKey { case name, daysLeft = "days_left" }

        public init(name: String, daysLeft: Int) {
            self.name = name
            self.daysLeft = daysLeft
        }
    }

    public struct Goal: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: Double?
        public var target: Double?
        public var unit: String
        public var percent: Double
        public var state: String
        public var per: String?
        public var todayLogged: Double?

        enum CodingKeys: String, CodingKey { case id, title, value, target, unit, percent, state, per, todayLogged = "today_logged" }

        public init(id: String, title: String, value: Double?, target: Double?, unit: String, percent: Double, state: String,
                    per: String? = nil, todayLogged: Double? = nil) {
            self.id = id
            self.title = title
            self.value = value
            self.target = target
            self.unit = unit
            self.percent = percent
            self.state = state
            self.per = per
            self.todayLogged = todayLogged
        }

        /// "4.2 of 5 days a week", "9 of 12".
        public var figure: String {
            let got = Glance.number(value ?? 0)
            guard let target else { return got }
            return "\(got) of \(Glance.number(target))" + (unit.isEmpty ? "" : " \(unit)")
        }

        public var isBehind: Bool { state == "behind" }

        /// How full its ring or bar is, 0 to 1.
        public var fraction: Double { min(max(percent / 100, 0), 1) }
    }

    /// 0.19.0 (SirisOS 12.50): one of the last 7 days of Apple Health, for the Sleep and Activity charts.
    public struct Day: Codable, Equatable, Sendable {
        public var date: String
        public var steps: Double?
        public var sleepHours: Double?
        public var exerciseMinutes: Double?
        public var mindfulMinutes: Double?
        public var activeEnergy: Double?
        public var restingHeartRate: Double?
        public var rested: Double?

        enum CodingKeys: String, CodingKey {
            case date, steps, rested
            case sleepHours = "sleep_hours", exerciseMinutes = "exercise_minutes", mindfulMinutes = "mindful_minutes"
            case activeEnergy = "active_energy", restingHeartRate = "resting_heart_rate"
        }

        public init(date: String, steps: Double? = nil, sleepHours: Double? = nil, exerciseMinutes: Double? = nil,
                    mindfulMinutes: Double? = nil, activeEnergy: Double? = nil, restingHeartRate: Double? = nil, rested: Double? = nil) {
            self.date = date
            self.steps = steps
            self.sleepHours = sleepHours
            self.exerciseMinutes = exerciseMinutes
            self.mindfulMinutes = mindfulMinutes
            self.activeEnergy = activeEnergy
            self.restingHeartRate = restingHeartRate
            self.rested = rested
        }

        /// "M", "T", "W" for the chart's axis.
        public var initial: String { Glance.weekdayInitial(date) }
    }

    /// 0.19.0: an event still to come today, for the Agenda widget.
    public struct AgendaItem: Codable, Equatable, Sendable {
        public var title: String
        public var start: String
        public var end: String?
        public var location: String?

        public init(title: String, start: String, end: String? = nil, location: String? = nil) {
            self.title = title
            self.start = start
            self.end = end
            self.location = location
        }

        public var startDate: Date? { Glance.date(start) }
        public var endDate: Date? { end.flatMap { Glance.date($0) } }

        /// On now: started, and not yet over.
        public func isOn(at now: Date) -> Bool {
            guard let s = startDate, s <= now else { return false }
            return (endDate ?? s.addingTimeInterval(1800)) > now
        }
    }

    /// 0.19.0: one of today's habits.
    public struct HabitItem: Codable, Equatable, Sendable {
        public var name: String
        public var done: Bool
        public var streak: Int

        public init(name: String, done: Bool, streak: Int = 0) {
            self.name = name
            self.done = done
            self.streak = streak
        }
    }

    /// 0.19.0: this week in SirisGym, Monday first.
    public struct GymWeek: Codable, Equatable, Sendable {
        public var days: [Bool]
        public var today: Int
        public var perWeek: Int?

        enum CodingKeys: String, CodingKey { case days, today, perWeek = "per_week" }

        public init(days: [Bool], today: Int, perWeek: Int? = nil) {
            self.days = days
            self.today = today
            self.perWeek = perWeek
        }

        public var trained: Int { days.filter { $0 }.count }

        /// "2 of 4 this week", "3 this week".
        public var line: String {
            if let perWeek, perWeek > 0 { return "\(trained) of \(perWeek) this week" }
            return "\(trained) this week"
        }
    }

    public var at: String?
    public var tasks: Tasks?
    public var event: Event?
    public var readiness: Readiness?
    public var gym: Gym?
    public var habits: Habits?
    public var renewal: Renewal?
    public var goals: [Goal]?
    public var days: [Day]?
    public var agenda: [AgendaItem]?
    public var habitList: [HabitItem]?
    public var gymWeek: GymWeek?
    public var sleepGoal: Double?
    /// 0.25.0: what the Tasks, Energy, Plants and Bin night widgets show (`GlanceMore.swift`).
    public var taskList: [TaskRow]?
    public var energy: Energy?
    public var plants: Plants?
    public var bins: Bins?

    enum CodingKeys: String, CodingKey {
        case at, tasks, event, readiness, gym, habits, renewal, goals, days, agenda, energy, plants, bins
        case habitList = "habit_list", gymWeek = "gym_week", sleepGoal = "sleep_goal", taskList = "task_list"
    }

    public init(at: String? = nil, tasks: Tasks? = nil, event: Event? = nil, readiness: Readiness? = nil, gym: Gym? = nil,
                habits: Habits? = nil, renewal: Renewal? = nil, goals: [Goal]? = nil, days: [Day]? = nil,
                agenda: [AgendaItem]? = nil, habitList: [HabitItem]? = nil, gymWeek: GymWeek? = nil, sleepGoal: Double? = nil,
                taskList: [TaskRow]? = nil, energy: Energy? = nil, plants: Plants? = nil, bins: Bins? = nil) {
        self.taskList = taskList
        self.energy = energy
        self.plants = plants
        self.bins = bins
        self.days = days
        self.agenda = agenda
        self.habitList = habitList
        self.gymWeek = gymWeek
        self.sleepGoal = sleepGoal
        self.at = at
        self.tasks = tasks
        self.event = event
        self.readiness = readiness
        self.gym = gym
        self.habits = habits
        self.renewal = renewal
        self.goals = goals
    }

    /// When the next event starts, if it can be read: with a time zone ("…T09:00:00+11:00", "…Z") or without one, as
    /// local time ("2026-12-19T09:00").
    public var eventStart: Date? { event.flatMap { Glance.date($0.start) } }

    /// "3 tasks", "1 task", "No tasks".
    public var tasksLine: String? {
        guard let tasks else { return nil }
        switch tasks.count {
        case 0: return "No tasks"
        case 1: return "1 task"
        default: return "\(tasks.count) tasks"
        }
    }

    /// "Habits 2/5".
    public var habitsLine: String? {
        guard let habits, habits.of > 0 else { return nil }
        return "Habits \(habits.done)/\(habits.of)"
    }

    /// "Ready 78", with the band if there's no score.
    public var readinessLine: String? {
        guard let readiness else { return nil }
        if let score = readiness.score { return "Ready \(Int(score.rounded()))" }
        return readiness.band.map { "Ready: \($0)" }
    }

    /// "Gym: Push", or "Trained today".
    public var gymLine: String? {
        guard let gym else { return nil }
        return gym.trainedToday ? "Trained today" : "Gym: \(gym.next)"
    }

    /// "Rego in 12 days", "Rego today".
    public var renewalLine: String? {
        guard let renewal else { return nil }
        switch renewal.daysLeft {
        case ..<1: return "\(renewal.name) today"
        case 1: return "\(renewal.name) tomorrow"
        default: return "\(renewal.name) in \(renewal.daysLeft) days"
        }
    }

    /// Last night: today's sleep, or yesterday's if today's hasn't arrived from the iPhone yet.
    public var lastNight: Double? {
        guard let days else { return nil }
        return days.reversed().prefix(2).compactMap(\.sleepHours).first(where: { $0 > 0 })
    }

    /// The week's average night, of the nights with sleep.
    public var sleepAverage: Double? {
        let nights = (days ?? []).compactMap(\.sleepHours).filter { $0 > 0 }
        return nights.isEmpty ? nil : nights.reduce(0, +) / Double(nights.count)
    }

    public var today: Day? { days?.last }

    /// "7h 24m", "8h".
    public static func hours(_ h: Double) -> String {
        let minutes = Int((h * 60).rounded())
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }

    /// "9.1k", "860", "12k".
    public static func compact(_ n: Double) -> String {
        if n < 1000 { return String(Int(n.rounded())) }
        let k = (n / 100).rounded() / 10
        return (k == k.rounded() ? String(Int(k)) : String(format: "%.1f", k)) + "k"
    }

    /// "M" for a Monday ("2026-12-14").
    public static func weekdayInitial(_ iso: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(iso.prefix(10))) else { return "" }
        let i = Calendar(identifier: .gregorian).component(.weekday, from: d)  // 1 is Sunday
        return ["S", "M", "T", "W", "T", "F", "S"][i - 1]
    }

    /// The goals that need a push first, as the server ordered them.
    public var topGoal: Goal? { goals?.first }

    /// "5", "4.2", "1,000".
    public static func number(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_AU")
        f.maximumFractionDigits = rounded == rounded.rounded() ? 0 : 1
        f.minimumFractionDigits = 0
        return f.string(from: NSNumber(value: rounded)) ?? String(rounded)
    }

    public static func date(_ text: String, timeZone: TimeZone = .current) -> Date? {
        if let d = WorkTime.date(text) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"] {
            f.dateFormat = format
            if let d = f.date(from: String(text.prefix(format.count - 2))) { return d }
        }
        return nil
    }
}

extension APIClient {
    /// 0.18.0: the widgets' glance, signed in as this device (SirisOS 12.49).
    public func glance() async throws -> Glance {
        try await get("/api/v1/glance/app")
    }
}

/// 0.18.0: a widget's tap opens one of SirisOS's pages in the app: `sirisos://open?path=/tasks`.
public enum AppLink {
    /// 0.21.0: the app's own fill-up screen, not one of SirisOS's pages.
    public static let fillUp = "/app/fill-up"
    /// 0.25.0: the app's own trip and receipt screens, from the Quick actions widget.
    public static let trip = "/app/trip"
    public static let receipt = "/app/receipt"
    /// 0.29.0: receipts filed from Apple Photos. SirisOS has a page there too, but only the app can delete the photos.
    public static let photoReceipts = "/life/photo-receipts"

    public static func url(_ path: String) -> URL {
        var c = URLComponents()
        c.scheme = "sirisos"
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "path", value: path)]
        return c.url ?? URL(string: "sirisos://open")!
    }

    /// The page to open, only one of SirisOS's own ("/tasks", "/year?goals=2027"); nil for anything else.
    public static func path(from url: URL) -> String? {
        guard url.scheme == "sirisos", url.host == "open" else { return nil }
        let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "path" }?.value ?? "/"
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\") else { return nil }
        return path
    }
}
