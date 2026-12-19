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

    public var at: String?
    public var tasks: Tasks?
    public var event: Event?
    public var readiness: Readiness?
    public var gym: Gym?
    public var habits: Habits?
    public var renewal: Renewal?
    public var goals: [Goal]?

    public init(at: String? = nil, tasks: Tasks? = nil, event: Event? = nil, readiness: Readiness? = nil, gym: Gym? = nil,
                habits: Habits? = nil, renewal: Renewal? = nil, goals: [Goal]? = nil) {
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
