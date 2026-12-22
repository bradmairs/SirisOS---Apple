import Foundation

/// 0.21.0: SirisOS's tasks, for the app's own Tasks screen (`GET /api/v1/tasks`, and `/tasks/many` from SirisOS 12.65).
public struct TaskItem: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public var title: String
    public var detail: String?
    public var due: String?
    public var time: String?
    public var repeats: String?
    public var everyDays: Int?
    public var area: String?

    enum CodingKeys: String, CodingKey {
        case id, title, detail, due, time, area
        case repeats = "repeat", everyDays = "every_days"
    }

    public init(id: String, title: String, detail: String? = nil, due: String? = nil, time: String? = nil,
                repeats: String? = nil, everyDays: Int? = nil, area: String? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.due = due
        self.time = time
        self.repeats = repeats
        self.everyDays = everyDays
        self.area = area
    }

    /// What goes under the title: when it's due (as far as the section doesn't already say) and how it repeats.
    public func line(today: String) -> String? {
        var parts: [String] = []
        if let due, due != today { parts.append(TaskDay.label(due, today: today)) }
        if let time { parts.append(time) }
        if let every = TaskRepeat.label(repeats, everyDays: everyDays) { parts.append(every) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The sections, in order, as SirisOS groups them.
public enum TaskGroup: String, CaseIterable, Sendable {
    case overdue, today, week, later, someday

    public var title: String {
        switch self {
        case .overdue: return "Overdue"
        case .today: return "Today"
        case .week: return "This week"
        case .later: return "Later"
        case .someday: return "Someday"
        }
    }
}

public enum TaskRepeat {
    /// What can be chosen for a task (one every so many days is only kept, not made, here).
    public static let choices: [(id: String, label: String)] = [
        ("none", "Never"), ("daily", "Every day"), ("weekdays", "Weekdays"), ("weekly", "Every week"),
        ("fortnightly", "Every fortnight"), ("monthly", "Every month"),
    ]

    public static func label(_ id: String?, everyDays: Int?) -> String? {
        guard let id, id != "none" else { return nil }
        if id == "every" { return everyDays.map { "Every \($0) days" } ?? "Repeats" }
        return choices.first { $0.id == id }?.label
    }
}

/// Days as SirisOS writes them ("2026-12-23"), counted without time zones getting in the way.
public enum TaskDay {
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }

    static func date(_ text: String) -> Date? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// Whole days from `today` to `day`: -1 is yesterday.
    public static func away(_ day: String, today: String) -> Int? {
        guard let a = date(today), let b = date(day) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    /// "Yesterday", "4 days ago", "Tomorrow", "Fri 25 Dec".
    public static func label(_ day: String, today: String) -> String {
        guard let n = away(day, today: today), let at = date(day), let short = CarDay.short(day) else { return day }
        switch n {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case ..<(-1): return "\(-n) days ago"
        default:
            let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            return "\(names[calendar.component(.weekday, from: at) - 1]) \(short)"
        }
    }
}

/// The list as SirisOS sends it.
public struct TaskBoard: Decodable, Equatable, Sendable {
    public var date: String
    public var groups: [String: [TaskItem]]
    /// Work tasks left out at the weekend.
    public var hiddenWork: Int?

    enum CodingKeys: String, CodingKey { case date, groups, hiddenWork = "hidden_work" }

    public init(date: String, groups: [String: [TaskItem]], hiddenWork: Int? = nil) {
        self.date = date
        self.groups = groups
        self.hiddenWork = hiddenWork
    }

    public struct Part: Identifiable, Equatable, Sendable {
        public let group: TaskGroup
        public let items: [TaskItem]
        public var id: String { group.rawValue }
    }

    /// The sections with something in them.
    public var parts: [Part] {
        TaskGroup.allCases.compactMap { g in
            guard let items = groups[g.rawValue], !items.isEmpty else { return nil }
            return Part(group: g, items: items)
        }
    }

    public var count: Int { TaskGroup.allCases.reduce(0) { $0 + (groups[$1.rawValue]?.count ?? 0) } }

    /// Without these, straight away, before SirisOS has answered.
    public func without(_ ids: Set<String>) -> TaskBoard {
        var copy = self
        copy.groups = groups.mapValues { $0.filter { !ids.contains($0.id) } }
        return copy
    }
}

public enum TaskAction: String, Sendable {
    case done, delete, move

    /// "3 tasks done", "“Call the vet” moved".
    public func said(_ count: Int, title: String?) -> String {
        let what = count == 1 ? title.map { "“\($0)”" } ?? "1 task" : "\(count) tasks"
        switch self {
        case .done: return "\(what) done"
        case .delete: return "\(what) deleted"
        case .move: return "\(what) moved"
        }
    }
}

public struct TasksChanged: Decodable, Equatable, Sendable {
    public let changed: Int
    /// What to undo it with, if SirisOS is keeping changes.
    public let undo: String?
}

struct TasksMany: Encodable {
    let ids: [String]
    let action: String
    let until: String?
}

/// A task as edited. No date is sent as null, which is what takes the date off; the area only goes if it was picked.
public struct TaskEdit: Encodable, Equatable, Sendable {
    public var title: String
    public var due: String?
    public var time: String?
    public var notes: String
    public var repeats: String
    public var area: String?

    enum CodingKeys: String, CodingKey { case title, due, time, notes, area, repeats = "repeat" }

    public init(title: String, due: String?, time: String?, notes: String, repeats: String, area: String? = nil) {
        self.title = title
        self.due = due
        self.time = time
        self.notes = notes
        self.repeats = repeats
        self.area = area
    }

    public init(_ item: TaskItem) {
        self.init(title: item.title, due: item.due, time: item.time, notes: item.detail ?? "", repeats: item.repeats ?? "none")
    }

    public var problem: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give the task a title." }
        if repeats != "none" && due == nil { return "A task that repeats needs a date." }
        return nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title.trimmingCharacters(in: .whitespacesAndNewlines), forKey: .title)
        try c.encode(due, forKey: .due)
        try c.encode(due == nil ? nil : time, forKey: .time)
        try c.encode(notes, forKey: .notes)
        try c.encode(repeats, forKey: .repeats)
        try c.encodeIfPresent(area, forKey: .area)
    }
}

extension APIClient {
    /// The tasks. At the weekend work ones are left out unless `all`.
    public func tasks(all: Bool = false) async throws -> TaskBoard {
        try await get("/api/v1/tasks" + (all ? "?all=true" : ""))
    }

    /// One or several at once, in one save, so one Undo takes it all back. `until` is for a move: a day, "tomorrow",
    /// "weekend" or "next-week", or nil for no date.
    public func changeTasks(_ ids: [String], _ action: TaskAction, until: String? = nil) async throws -> TasksChanged {
        try await post("/api/v1/tasks/many", TasksMany(ids: ids, action: action.rawValue, until: until))
    }

    /// "pay rego on Friday": SirisOS works out the day.
    public func addTask(_ text: String) async throws {
        _ = try await request("POST", "/api/v1/tasks", body: Self.encoder.encode(["text": text]))
    }

    public func editTask(_ id: String, _ edit: TaskEdit) async throws {
        _ = try await request("PATCH", "/api/v1/tasks/\(id)", body: Self.encoder.encode(edit))
    }

    public func undoChange(_ id: String) async throws {
        _ = try await request("POST", "/api/v1/changes/\(id)/undo", body: nil)
    }
}
