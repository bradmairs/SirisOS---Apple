import Foundation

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

/// What can be done to several tasks at once (`/tasks/many`, SirisOS 12.65).
public enum TaskAction: String, Sendable {
    case done, delete, move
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

extension APIClient {
    /// One or several at once, in one save, so one Undo takes it all back. `until` is for a move: a day, "tomorrow",
    /// "weekend" or "next-week", or nil for no date.
    public func changeTasks(_ ids: [String], _ action: TaskAction, until: String? = nil) async throws -> TasksChanged {
        try await post("/api/v1/tasks/many", TasksMany(ids: ids, action: action.rawValue, until: until))
    }
}
