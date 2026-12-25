import Foundation

/// 0.26.0: SirisOS's list of what changed in the last 30 days (`GET /api/v1/changes`, SirisOS 12.64), for shake to undo.
public struct ChangeLog: Decodable, Equatable, Sendable {
    /// One save: usually one change, or several made together, which are undone together.
    public struct Save: Decodable, Equatable, Identifiable, Sendable {
        public struct Change: Decodable, Equatable, Sendable {
            public let action: String  // added, removed or changed
            public let label: String
            public let detail: [String]?
        }

        public let id: String
        public let at: String
        public let area: String
        public let total: Int
        public let undoable: Bool
        public let changes: [Change]

        public init(id: String, at: String, area: String, total: Int, undoable: Bool, changes: [Change]) {
            self.id = id
            self.at = at
            self.area = area
            self.total = total
            self.undoable = undoable
            self.changes = changes
        }

        /// "Tasks: “Call the vet” changed, 5 minutes ago", with what changed on it below.
        public func question(now: Date = Date()) -> String {
            var what = "\(total) changes"
            if total == 1, let c = changes.first { what = "“\(c.label)” \(c.action)" }
            var text = "\(area): \(what)"
            if let when = Self.ago(at, now: now) { text += ", \(when)" }
            if total == 1, let detail = changes.first?.detail, !detail.isEmpty { text += ".\n" + detail.joined(separator: "\n") }
            return text
        }

        static func ago(_ at: String, now: Date) -> String? {
            guard let date = ChangeLog.date(at) else { return nil }
            let minutes = Int(now.timeIntervalSince(date) / 60)
            switch minutes {
            case ..<1: return "just now"
            case 1: return "a minute ago"
            case ..<60: return "\(minutes) minutes ago"
            case ..<120: return "an hour ago"
            case ..<(24 * 60): return "\(minutes / 60) hours ago"
            case ..<(48 * 60): return "a day ago"
            default: return "\(minutes / (24 * 60)) days ago"
            }
        }
    }

    public let saves: [Save]

    /// The newest that hasn't been undone.
    public var newest: Save? { saves.first { $0.undoable } }

    /// "2026-12-25T01:02:03+00:00", with or without parts of a second.
    static func date(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        plain.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = plain.date(from: text) { return date }
        // Python writes six places, which Foundation doesn't always read.
        return ISO8601DateFormatter().date(from: text.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression))
    }
}

public struct ChangeUndone: Decodable, Equatable, Sendable {
    /// "Tasks: Call the vet is back as it was".
    public let text: String?
}

extension APIClient {
    /// The newest change you made that can still be undone.
    public func newestChange() async throws -> ChangeLog.Save? {
        let log: ChangeLog = try await get("/api/v1/changes?by=me&limit=10")
        return log.newest
    }

    /// What it says afterwards.
    public func undoNewest(_ id: String) async throws -> String {
        let data = try await request("POST", "/api/v1/changes/\(id)/undo", body: nil)
        return (try? Self.decoder.decode(ChangeUndone.self, from: data))?.text ?? "Undone"
    }
}
