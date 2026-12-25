import Foundation

/// 0.26.0: what SirisOS's Health page shows (`GET /api/v1/health`), for the app's own Health screen.
///
/// Read part by part: a part SirisOS leaves out, or sends in a shape this app doesn't know, is only missing from the
/// screen, and the rest still shows.
public struct HealthBoard: Decodable, Equatable, Sendable {
    public struct Readiness: Decodable, Equatable, Sendable {
        public struct Part: Decodable, Equatable, Identifiable, Sendable {
            public let key: String
            public let text: String
            public let score: Double
            public var id: String { key }
        }

        public let score: Double
        public let band: String
        public let advice: String
        public let early: Bool?
        public let locked: Bool?
        public let contributors: [Part]?
    }

    public struct Energy: Decodable, Equatable, Sendable {
        public struct Moment: Decodable, Equatable, Sendable {
            public let time: String
            public let value: Double
        }

        public let now: Double
        public let start: Double
        public let wake: String?
        public let summary: String?
        public let timeline: [Moment]?
    }

    public struct Strain: Decodable, Equatable, Sendable {
        public struct Day: Decodable, Equatable, Identifiable, Sendable {
            public let date: String
            public let strain: Double
            public var id: String { date }
        }

        public let today: Double
        public let target: [Double]
        public let advice: String?
        public let week: [Day]?
    }

    public struct Night: Decodable, Equatable, Identifiable, Sendable {
        public let date: String
        public let hours: Double?
        public let deep: Double?
        public let rem: Double?
        public let core: Double?
        public let awake: Double?
        public let start: String?
        public let end: String?
        public var id: String { date }
    }

    public struct Sleep: Decodable, Equatable, Sendable {
        public let need: Double?
        public let last: Night?
        public let score: Double?
        public let debt: Double?
        public let debtNights: Int?
        public let average: Double?
        public let nights: [Night]?

        enum CodingKeys: String, CodingKey {
            case need, score, nights
            case last = "last_night", debt = "debt_h", debtNights = "debt_nights", average = "average_7d"
        }
    }

    public struct Activity: Decodable, Equatable, Sendable {
        public let steps: Double?
        public let energy: Double?
        public let exercise: Double?

        enum CodingKeys: String, CodingKey {
            case steps, energy = "active_energy_kcal", exercise = "exercise_minutes"
        }
    }

    public struct Vital: Decodable, Equatable, Identifiable, Sendable {
        public struct Point: Decodable, Equatable, Sendable {
            public let date: String
            public let value: Double?
        }

        public let key: String
        public let label: String
        public let unit: String
        public let value: Double
        public let baseline: Double?
        public let state: String
        public let series: [Point]?
        public var id: String { key }
    }

    public struct Weight: Decodable, Equatable, Sendable {
        public let trend: Double
        public let perWeek: Double
        public let toGo: Double?

        enum CodingKeys: String, CodingKey { case trend, perWeek = "per_week", toGo = "to_go_kg" }
    }

    public struct Trend: Decodable, Equatable, Identifiable, Sendable {
        public let key: String
        public let label: String
        public let change: Double
        public let direction: String
        public let good: Bool?
        public var id: String { key }

        enum CodingKeys: String, CodingKey { case key, label, direction, good, change = "change_pct" }

        /// "up 12%", "steady".
        public var line: String { direction == "steady" ? "steady" : "\(direction) \(Int(abs(change).rounded()))%" }
    }

    public struct Insight: Decodable, Equatable, Sendable {
        public let text: String
        public let good: Bool?
    }

    public struct Unwell: Decodable, Equatable, Sendable {
        public let today: [String]
        public let level: String?

        public var line: String {
            let signs = today.joined(separator: ", ")
            return level == "early" ? "Early signs you may be getting run down: \(signs). An easy day and an early night help."
                : "Your body may be fighting something off: \(signs). Go easy today."
        }
    }

    public struct Bedtime: Decodable, Equatable, Sendable {
        public let bedtime: String
        public let text: String?
    }

    public let today: String
    public let available: Bool
    public let guest: Bool
    /// Whether SirisAI answered, when there's nothing to show.
    public let answered: Bool
    public let readiness: Readiness?
    public let history: [Day]
    public let energy: Energy?
    public let strain: Strain?
    public let sleep: Sleep?
    public let activity: Activity?
    public let vitals: [Vital]
    public let weight: Weight?
    public let unwell: Unwell?
    public let trends: [Trend]
    public let insights: [Insight]
    public let bedtime: Bedtime?

    /// One morning's readiness.
    public struct Day: Decodable, Equatable, Identifiable, Sendable {
        public let date: String
        public let score: Double?
        public var id: String { date }
    }

    struct Sources: Decodable { let sirisai: Bool? }

    enum CodingKeys: String, CodingKey {
        case today, available, sources, readiness, energy, strain, sleep, activity, vitals, weight, trends, insights, bedtime
        case guest = "guest_mode", history = "readiness_history", unwell = "getting_sick"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func part<T: Decodable>(_ key: CodingKeys, _ type: T.Type = T.self) -> T? {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil
        }
        today = try c.decode(String.self, forKey: .today)
        available = try c.decode(Bool.self, forKey: .available)
        guest = part(.guest) ?? false
        answered = part(.sources, Sources.self)?.sirisai ?? true
        readiness = part(.readiness)
        history = part(.history) ?? []
        energy = part(.energy)
        strain = part(.strain)
        sleep = part(.sleep)
        activity = part(.activity)
        vitals = part(.vitals) ?? []
        weight = part(.weight)
        unwell = part(.unwell)
        trends = part(.trends) ?? []
        insights = part(.insights) ?? []
        bedtime = part(.bedtime)
    }
}

/// How the Health screen writes things, as SirisOS's page does.
public enum HealthWords {
    /// 7.4 is "7h 24m".
    public static func hours(_ h: Double?) -> String {
        guard let h, h.isFinite, h >= 0 else { return "–" }
        let minutes = Int((h * 60).rounded())
        return String(format: "%dh %02dm", minutes / 60, minutes % 60)
    }

    /// "2026-10-29 22:38:00 +1100" or "22:30" is "10:38 pm".
    public static func clock(_ stamp: String?) -> String? {
        guard let stamp, let r = stamp.range(of: "[0-9]{2}:[0-9]{2}", options: .regularExpression) else { return nil }
        let p = stamp[r].split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, p[0] < 24 else { return nil }
        return String(format: "%d:%02d %@", (p[0] + 11) % 12 + 1, p[1], p[0] < 12 ? "am" : "pm")
    }

    /// 71 is "71", 36.45 is "36.5".
    public static func figure(_ v: Double) -> String {
        let one = (v * 10).rounded() / 10
        return one == one.rounded() ? String(format: "%.0f", one) : String(format: "%.1f", one)
    }
}

/// The last figures, kept on the iPhone so Health opens at once and still shows with no connection. Only the newest
/// answer is kept, and it goes when the iPhone is unpaired or SirisOS is in guest mode.
public struct HealthCache: Sendable {
    public struct Kept: Equatable, Sendable {
        public let board: HealthBoard
        public let at: Date
    }

    let file: URL

    public init(file: URL) { self.file = file }

    public static func standard() -> HealthCache {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return HealthCache(file: dir.appendingPathComponent("health-last.json"))
    }

    public func load() -> Kept? {
        guard let data = try? Data(contentsOf: file), let board = try? APIClient.decoder.decode(HealthBoard.self, from: data) else { return nil }
        let at = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        return Kept(board: board, at: at ?? .distantPast)
    }

    /// Keep an answer that has figures in it. One that hasn't (SirisAI not answering) leaves the last ones alone.
    public func keep(_ data: Data, _ board: HealthBoard) {
        if board.guest { return clear() }
        guard board.available else { return }
        #if os(iOS)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: file, options: .atomic)
        #endif
    }

    public func clear() { try? FileManager.default.removeItem(at: file) }
}

extension APIClient {
    /// Health as SirisOS has it now, kept for next time.
    public func health(keeping cache: HealthCache) async throws -> HealthBoard {
        let data = try await request("GET", "/api/v1/health", body: nil, timeout: 30)
        let board = try Self.decoder.decode(HealthBoard.self, from: data)
        cache.keep(data, board)
        return board
    }
}
