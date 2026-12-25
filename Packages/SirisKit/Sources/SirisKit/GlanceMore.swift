import Foundation

/// 0.25.0: the Tasks, Energy, Plants, Bin night and How rested widgets' parts of the glance. Every one can be missing:
/// an older SirisOS doesn't send them, and the widget says so.
extension Glance {
    /// A task to do: overdue, today's or this week's.
    public struct TaskRow: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var due: String?
        public var time: String?
        public var group: String

        public init(id: String, title: String, due: String? = nil, time: String? = nil, group: String = "today") {
            self.id = id
            self.title = title
            self.due = due
            self.time = time
            self.group = group
        }

        /// "2 days ago", "09:00", "Tomorrow"; nil for one that's simply today's.
        public func when(today: String) -> String? {
            guard let due, due != today else { return time }
            return TaskDay.label(due, today: today)
        }

        public func isLate(today: String) -> Bool { due.map { $0 < today } ?? false }
    }

    /// What's left in the tank today (SirisAI's energy, My SETSTRA's charge).
    public struct Energy: Codable, Equatable, Sendable {
        public struct Point: Codable, Equatable, Sendable {
            public var time: String
            public var value: Double

            public init(time: String, value: Double) {
                self.time = time
                self.value = value
            }
        }

        public var now: Double?
        public var start: Double?
        public var band: String?
        public var summary: String?
        public var timeline: [Point]?

        public init(now: Double?, start: Double? = nil, band: String? = nil, summary: String? = nil, timeline: [Point]? = nil) {
            self.now = now
            self.start = start
            self.band = band
            self.summary = summary
            self.timeline = timeline
        }

        public enum Level: Sendable { case charged, steady, low, drained }

        /// The same cut-offs as My SETSTRA's charge.
        public var level: Level {
            switch now ?? 0 {
            case 70...: return .charged
            case 45..<70: return .steady
            case 25..<45: return .low
            default: return .drained
            }
        }

        public var word: String {
            if let band { return band }
            switch level {
            case .charged: return "Charged"
            case .steady: return "Steady"
            case .low: return "Low"
            case .drained: return "Drained"
            }
        }
    }

    public struct Plants: Codable, Equatable, Sendable {
        public struct Due: Codable, Equatable, Sendable, Identifiable {
            public var id: String
            public var name: String
            public var late: Int

            public init(id: String, name: String, late: Int = 0) {
                self.id = id
                self.name = name
                self.late = late
            }
        }

        public struct Next: Codable, Equatable, Sendable {
            public var name: String
            public var days: Int

            public init(name: String, days: Int) {
                self.name = name
                self.days = days
            }
        }

        public var of: Int
        public var due: [Due]
        public var next: Next?

        public init(of: Int, due: [Due], next: Next? = nil) {
            self.of = of
            self.due = due
            self.next = next
        }

        /// "3 to water", "Fern in 4 days", "All watered", "No plants yet".
        public var line: String {
            if of == 0 { return "No plants yet" }
            if !due.isEmpty { return "\(due.count) to water" }
            guard let next else { return "All watered" }
            return next.days == 1 ? "\(next.name) tomorrow" : "\(next.name) in \(next.days) days"
        }
    }

    public struct Bins: Codable, Equatable, Sendable {
        public var date: String
        public var kinds: [String]
        public var text: String

        public init(date: String, kinds: [String], text: String) {
            self.date = date
            self.kinds = kinds
            self.text = text
        }

        /// Whole days until collection, counted from `today` ("2026-12-25"), so a glance kept overnight is still right;
        /// nil once it's been.
        public func days(today: String) -> Int? {
            guard let n = TaskDay.away(date, today: today), n >= 0 else { return nil }
            return n
        }

        /// "Out tonight", "Collected today", "Thu 31 Dec".
        public func when(today: String) -> String? {
            switch days(today: today) {
            case nil: return nil
            case 0: return "Collected today"
            case 1: return "Out tonight"
            default: return TaskDay.label(date, today: today)
            }
        }
    }

    /// "2026-12-25": the day it is, where the iPhone is.
    public static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let p = c.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// This morning's "how rested?", 1 to 5; nil until it's answered, and never yesterday's.
    public func rested(on day: String) -> Int? {
        days?.last { $0.date == day }?.rested.map { Int($0.rounded()) }
    }

    /// Whether what's kept is from `day`: energy from yesterday says nothing about today.
    public func isFrom(_ day: String) -> Bool { at.map { $0.hasPrefix(day) } ?? true }

    /// The words for 1 to 5, as SirisOS asks it.
    public static let restedWords = ["Exhausted", "Tired", "OK", "Rested", "Great"]

    // MARK: - A tap in a widget, shown at once in the kept glance

    public func ticked(_ id: String) -> Glance {
        guard let row = taskList?.first(where: { $0.id == id }) else { return self }
        var g = self
        g.taskList?.removeAll { $0.id == id }
        if row.group != "week", let tasks {  // the count is of what's overdue and today's
            g.tasks = Tasks(count: max(0, tasks.count - 1), next: g.taskList?.first { $0.group != "week" }?.title)
        }
        return g
    }

    public func watered(_ ids: [String]) -> Glance {
        var g = self
        g.plants?.due.removeAll { ids.contains($0.id) }
        return g
    }

    public func rated(_ rating: Int, on day: String) -> Glance {
        var g = self
        if let i = g.days?.lastIndex(where: { $0.date == day }) {
            g.days?[i].rested = Double(rating)
        } else {
            g.days = (g.days ?? []) + [Day(date: day, rested: Double(rating))]
        }
        return g
    }
}

private struct Watered: Encodable { let ids: [String] }
private struct Rested: Encodable { let rating: Int; let date: String }

extension APIClient {
    /// The Plants widget's Watered (SirisOS 12.81).
    public func waterPlants(_ ids: [String]) async throws {
        _ = try await request("POST", "/api/v1/plants/watered", body: Self.encoder.encode(Watered(ids: ids)))
    }

    /// The How rested widget's answer, 1 to 5, for `day` (the morning it was asked).
    public func rateRest(_ rating: Int, day: String) async throws {
        _ = try await request("POST", "/api/v1/health/rested", body: Self.encoder.encode(Rested(rating: min(max(rating, 1), 5), date: day)))
    }
}
