import Foundation

/// Apple Reminders as SirisOS's task list (0.28.0). The app sends everything in Reminders, SirisOS answers with what to
/// change there, the app does it and sends everything again, until there's nothing left. See SirisOS's app/tasks/reminders.py.
/// What's here is the part that doesn't need EventKit, so it can be tested.
public struct RemindersItem: Codable, Equatable, Sendable {
    public var id: String
    /// iCloud's own id: the same on every device.
    public var ext: String?
    public var list: String
    public var title: String
    public var notes: String
    public var due: String?
    public var time: String?
    public var `repeat`: String
    public var every_days: Int?
    /// A repeat SirisOS has no name for, in words.
    public var words: String?
    public var done: Bool
    public var done_at: String?
    /// The task SirisOS made it for.
    public var mark: String?

    public init(id: String, ext: String?, list: String, title: String, notes: String = "", due: String? = nil, time: String? = nil,
                repeats: ReminderRepeat.Named = .init(name: "none"), done: Bool = false, doneAt: Date? = nil, mark: String? = nil) {
        self.id = id
        self.ext = ext
        self.list = list
        self.title = title
        self.notes = notes
        self.due = due
        self.time = time
        self.repeat = repeats.name
        self.every_days = repeats.everyDays
        self.words = repeats.words
        self.done = done
        self.done_at = doneAt.map { ISO8601DateFormatter().string(from: $0) }
        self.mark = mark
    }
}

public struct RemindersList: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let `default`: Bool

    public init(id: String, name: String, isDefault: Bool) {
        self.id = id
        self.name = name
        self.default = isDefault
    }
}

/// How one change went.
public struct RemindersResult: Codable, Equatable, Sendable {
    public let kind: String
    public let task: String
    public let ok: Bool
    public let id: String?
    public let ext: String?
    public let error: String?

    public init(_ op: RemindersOp, id: String? = nil, ext: String? = nil, error: String? = nil) {
        kind = op.kind
        task = op.task
        ok = error == nil
        self.id = id
        self.ext = ext
        self.error = error.map { String($0.prefix(300)) }
    }
}

public struct RemindersSnapshot: Encodable, Sendable {
    public var lists: [RemindersList]
    public var reminders: [RemindersItem]
    public var results: [RemindersResult] = []
    public var connect = false
    public var take_over = false

    public init(lists: [RemindersList], reminders: [RemindersItem]) {
        self.lists = lists
        self.reminders = reminders
    }
}

/// One thing to do in Reminders. A field that isn't there stays as it is; one that's null is cleared.
public struct RemindersOp: Decodable, Equatable, Sendable {
    public enum Field<Value: Decodable & Equatable & Sendable>: Equatable, Sendable {
        case leave, clear
        case set(Value)
    }

    public let kind: String
    public let task: String
    public let id: String?
    public let ext: String?
    public let title: String?
    public let notes: Field<String>
    public let due: Field<String>
    public let time: Field<String>
    public let repeats: Field<String>
    public let everyDays: Int?
    /// Let go of: a repeat stops instead of moving to its next date.
    public let end: Bool

    enum CodingKeys: String, CodingKey {
        case kind, task, id, ext, title, notes, due, time, end
        case repeats = "repeat"
        case everyDays = "every_days"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func field(_ key: CodingKeys) throws -> Field<String> {
            guard c.contains(key) else { return .leave }
            return try c.decodeIfPresent(String.self, forKey: key).map(Field.set) ?? .clear
        }
        kind = try c.decode(String.self, forKey: .kind)
        task = try c.decode(String.self, forKey: .task)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        ext = try c.decodeIfPresent(String.self, forKey: .ext)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        notes = try field(.notes)
        due = try field(.due)
        time = try field(.time)
        repeats = try field(.repeats)
        everyDays = try c.decodeIfPresent(Int.self, forKey: .everyDays)
        end = try c.decodeIfPresent(Bool.self, forKey: .end) ?? false
    }
}

public struct RemindersReply: Decodable, Equatable, Sendable {
    public let connected: Bool
    /// "new" (never connected), "off" (undone in SirisOS), "other" (another iPhone does it), "empty", "undoing".
    public let reason: String?
    public let other: String?
    public let ops: [RemindersOp]
    public let tasks: Int?
    public let held: Int?
}

/// GET /api/v1/tasks/reminders, the part the app needs.
public struct RemindersStatus: Decodable, Equatable, Sendable {
    public let state: String
}

/// A repeat, between SirisOS's names and Apple's rules.
public struct ReminderRepeat: Equatable, Sendable {
    public enum Frequency: Equatable, Sendable { case daily, weekly, monthly, yearly, other }

    /// As SirisOS has it: "weekly", or "every" with a number of days, or "custom" with it in words.
    public struct Named: Equatable, Sendable {
        public let name: String
        public let everyDays: Int?
        public let words: String?

        public init(name: String, everyDays: Int? = nil, words: String? = nil) {
            self.name = name
            self.everyDays = everyDays
            self.words = words
        }
    }

    public let frequency: Frequency
    public let interval: Int
    /// 1 is Sunday, as Apple counts them.
    public let weekdays: [Int]
    /// Anything SirisOS can't say: an end, a day of the month that isn't the due date's, "the second Tuesday".
    public let more: Bool

    public init(_ frequency: Frequency, every interval: Int = 1, weekdays: [Int] = [], more: Bool = false) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.weekdays = weekdays.sorted()
        self.more = more
    }

    static let workdays = [2, 3, 4, 5, 6]

    /// `dueWeekday` is the due date's: weekly on that same day is just "weekly".
    public func named(dueWeekday: Int?) -> Named {
        let plain = weekdays.isEmpty || (dueWeekday != nil && weekdays == [dueWeekday])
        if !more {
            switch frequency {
            case .daily where weekdays.isEmpty && interval <= 730:
                return interval == 1 ? Named(name: "daily") : Named(name: "every", everyDays: interval)
            case .weekly where weekdays == Self.workdays && interval == 1:
                return Named(name: "weekdays")
            case .weekly where plain && interval <= 104:
                return interval == 1 ? Named(name: "weekly") : interval == 2 ? Named(name: "fortnightly") : Named(name: "every", everyDays: 7 * interval)
            case .monthly where weekdays.isEmpty && interval == 1:
                return Named(name: "monthly")
            default:
                break
            }
        }
        return Named(name: "custom", words: words)
    }

    var words: String {
        let unit: String
        switch frequency {
        case .daily: unit = "day"
        case .weekly: unit = "week"
        case .monthly: unit = "month"
        case .yearly: unit = "year"
        case .other: return "Repeats"
        }
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let on = frequency == .weekly ? weekdays.filter { (1...7).contains($0) }.map { names[$0 - 1] }.joined(separator: ", ") : ""
        return (interval == 1 ? "Every \(unit)" : "Every \(interval) \(unit)s") + (on.isEmpty ? "" : " on \(on)")
    }

    /// The rule for one of SirisOS's names; nil for "none".
    public static func rule(_ name: String, everyDays: Int?) -> ReminderRepeat? {
        switch name {
        case "daily": return .init(.daily)
        case "weekdays": return .init(.weekly, weekdays: workdays)
        case "weekly": return .init(.weekly)
        case "fortnightly": return .init(.weekly, every: 2)
        case "monthly": return .init(.monthly)
        case "every": return .init(.daily, every: everyDays ?? 30)
        default: return nil
        }
    }
}

/// A reminder's date and time, between SirisOS's words and Apple's date parts.
public enum ReminderDay {
    /// `parts` as Reminders has them. One set in another time zone is put into this phone's.
    public static func read(_ parts: DateComponents?, calendar: Calendar = .current) -> (due: String?, time: String?) {
        guard var p = parts, p.year != nil, p.month != nil, p.day != nil else { return (nil, nil) }
        var here = Calendar(identifier: .gregorian)
        here.timeZone = calendar.timeZone
        if let zone = p.timeZone, zone != here.timeZone, p.hour != nil {
            var there = Calendar(identifier: .gregorian)
            there.timeZone = zone
            p.calendar = there
            if let at = there.date(from: p) { p = here.dateComponents([.year, .month, .day, .hour, .minute], from: at) }
        }
        guard let y = p.year, let m = p.month, let d = p.day else { return (nil, nil) }
        let time = p.hour.map { String(format: "%02d:%02d", $0, p.minute ?? 0) }
        return (String(format: "%04d-%02d-%02d", y, m, d), time)
    }

    /// Nil when `due` isn't a day. With no time it's all day, as Reminders does it.
    public static func parts(due: String, time: String?, calendar: Calendar = .current) -> DateComponents? {
        let day = due.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3 else { return nil }
        var here = Calendar(identifier: .gregorian)
        here.timeZone = calendar.timeZone
        var p = DateComponents(calendar: here, year: day[0], month: day[1], day: day[2])
        let clock = (time ?? "").split(separator: ":").compactMap { Int($0) }
        if clock.count == 2 {
            p.timeZone = here.timeZone
            p.hour = clock[0]
            p.minute = clock[1]
        }
        return p
    }
}

/// How a reminder SirisOS made is known again: its link, which also opens Tasks when it's tapped.
public enum ReminderMark {
    private static let start = "/tasks?task="

    public static func url(_ task: String) -> URL { AppLink.url(start + task) }

    public static func task(_ url: URL?) -> String? {
        guard let url, let path = AppLink.path(from: url), path.hasPrefix(start) else { return nil }
        let id = String(path.dropFirst(start.count))
        return !id.isEmpty && id.count <= 40 && id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? id : nil
    }
}

extension APIClient {
    public func remindersStatus() async throws -> RemindersStatus { try await get("/api/v1/tasks/reminders") }

    public func syncReminders(_ snapshot: RemindersSnapshot) async throws -> RemindersReply {
        let data = try await request("POST", "/api/v1/tasks/reminders/sync", body: Self.encoder.encode(snapshot), timeout: 60)
        return try Self.decoder.decode(RemindersReply.self, from: data)
    }

    /// iOS doesn't let the app use Reminders any more: SirisOS says so on Tasks, and alerts for what can't get there.
    public func remindersLost() async {
        _ = try? await request("POST", "/api/v1/tasks/reminders/lost", body: nil)
    }
}
