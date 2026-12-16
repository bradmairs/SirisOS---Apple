import Foundation

/// 0.14.0: Work's Now tracker (SirisOS 12.38), one timer on the server for every device. The app shows what's running
/// on the Lock Screen and in the Dynamic Island, and Siri starts, switches, pauses and stops it.

/// What's running, as `GET /api/v1/work/tracker` has it.
public struct TrackerRunning: Decodable, Sendable, Equatable {
    public struct Focus: Decodable, Sendable, Equatable {
        public let minutes: Int
        public let ends: String
    }

    public let what: String
    public let code: String?
    public let project: String?
    public let started: String
    public let start: String?
    public let elapsed_min: Int?
    public let focus: Focus?
}

public struct TrackerPaused: Decodable, Sendable, Equatable {
    public let what: String
    public let since: String?
}

/// An entry the tracker wrote down when something stopped or switched.
public struct TrackerEntry: Decodable, Sendable, Equatable {
    public let what: String
    public let hours: Double
    public let start: String?
    public let end: String?
}

public struct TrackerItem: Decodable, Sendable, Equatable {
    public let what: String
    public let code: String?
}

public struct TrackerWord: Decodable, Sendable, Equatable {
    public let word: String
    public let code: String?
    public let project: String?
}

public struct TrackerState: Decodable, Sendable, Equatable {
    public let running: TrackerRunning?
    public let paused: TrackerPaused?
    public let today_h: Double
    public let recent: [TrackerItem]
    public let codewords: [TrackerWord]
    public let closed: TrackerEntry?

    /// A line for Siri: "Now on Melrose East Pump Station, since 9:05. Team meeting: 0.5 h written down."
    public var summary: String {
        var parts: [String] = []
        if let closed {
            parts.append("\(closed.what): \(WorkTime.hours(closed.hours)) written down.")
        }
        if let r = running {
            parts.append("Now on \(r.what)" + (r.start.map { ", since \($0)" } ?? "") + ".")
        } else if let p = paused {
            parts.append("\(p.what) is paused.")
        } else {
            parts.append("Nothing's running.")
        }
        if today_h > 0 { parts.append("\(WorkTime.hours(today_h)) today.") }
        return parts.joined(separator: " ")
    }

    /// What the Lock Screen shows, or nil when nothing's running.
    public var activity: TrackerActivityState? {
        guard let r = running, let started = WorkTime.date(r.started) else { return nil }
        let detail = [r.code ?? "", (r.project ?? "") == r.what ? "" : (r.project ?? "")].filter { !$0.isEmpty }.joined(separator: " · ")
        return TrackerActivityState(what: r.what, detail: detail, started: started, focusEnds: r.focus.flatMap { WorkTime.date($0.ends) })
    }

    /// The names to offer for "Switch to…": codewords first, then recent things.
    public var choices: [String] {
        var out: [String] = []
        for name in codewords.map(\.word) + recent.map(\.what) where !out.contains(where: { $0.lowercased() == name.lowercased() }) {
            out.append(name)
        }
        return out
    }
}

/// The Live Activity's state: what's running, its code and project, when it started, and a focus block's end.
public struct TrackerActivityState: Codable, Hashable, Sendable {
    public var what: String
    public var detail: String
    public var started: Date
    public var focusEnds: Date?

    public init(what: String, detail: String, started: Date, focusEnds: Date? = nil) {
        self.what = what; self.detail = detail; self.started = started; self.focusEnds = focusEnds
    }
}

public enum WorkTime {
    /// The server's times ("2026-12-16T09:05:00+11:00").
    public static func date(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }

    /// "1.5 h", "0.25 h".
    public static func hours(_ h: Double) -> String {
        let rounded = (h * 100).rounded() / 100
        return (rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%g", rounded)) + " h"
    }
}

private struct TrackerStart: Encodable {
    let text: String
}

private struct NoBody: Encodable {}

extension APIClient {
    public func tracker() async throws -> TrackerState {
        try await get("/api/v1/work/tracker")
    }

    /// Start something, or switch to it: what was running is written down at this minute.
    public func startTask(_ text: String) async throws -> TrackerState {
        try await post("/api/v1/work/tracker/start", TrackerStart(text: text))
    }

    public func pauseTask() async throws -> TrackerState {
        try await post("/api/v1/work/tracker/pause", NoBody())
    }

    public func resumeTask() async throws -> TrackerState {
        try await post("/api/v1/work/tracker/resume", NoBody())
    }

    public func stopTask() async throws -> TrackerState {
        try await post("/api/v1/work/tracker/stop", NoBody())
    }

    /// "Still on X?": yes.
    public func keepTask() async throws -> TrackerState {
        try await post("/api/v1/work/tracker/keep", NoBody())
    }
}
