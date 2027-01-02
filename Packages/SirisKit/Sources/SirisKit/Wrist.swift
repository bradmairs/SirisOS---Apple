import Foundation

/// 0.31.0: SirisOS on the Watch. The iPhone asks SirisOS for everything here (`GET /api/v1/watch`) and hands it over;
/// the Watch never talks to the server itself.

/// What the Watch and its face show. Any part can be missing: guest mode, or SirisAI didn't answer in time.
public struct WristFace: Codable, Equatable, Sendable {
    public struct Readiness: Codable, Equatable, Sendable {
        public var score: Double
        public var band: String?
        public var withoutSleep: Bool?
        enum CodingKeys: String, CodingKey { case score, band, withoutSleep = "without_sleep" }
        public init(score: Double, band: String? = nil, withoutSleep: Bool? = nil) { self.score = score; self.band = band; self.withoutSleep = withoutSleep }
    }

    public struct Battery: Codable, Equatable, Sendable {
        public var now: Double
        public var band: String?
        public init(now: Double, band: String? = nil) { self.now = now; self.band = band }
    }

    public struct Strain: Codable, Equatable, Sendable {
        public var today: Double
        public var target: [Double]?
        public init(today: Double, target: [Double]? = nil) { self.today = today; self.target = target }

        /// "Aim for 10 to 14".
        public var aim: String? {
            guard let target, target.count == 2 else { return nil }
            return "Aim for \(Glance.number(target[0])) to \(Glance.number(target[1]))"
        }
    }

    public struct Habit: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var done: Bool
        public var streak: Int
        public init(id: String, name: String, done: Bool, streak: Int = 0) { self.id = id; self.name = name; self.done = done; self.streak = streak }
    }

    public struct Tag: Codable, Equatable, Sendable, Identifiable {
        public var key: String
        public var label: String
        public var on: Bool
        public var front: Bool
        public var fromHealth: Bool
        public var id: String { key }
        enum CodingKeys: String, CodingKey { case key, label, on, front, fromHealth = "from_health" }
        public init(key: String, label: String, on: Bool, front: Bool = true, fromHealth: Bool = false) {
            self.key = key; self.label = label; self.on = on; self.front = front; self.fromHealth = fromHealth
        }
    }

    public struct Tags: Codable, Equatable, Sendable {
        /// The evening they're about ("2026-12-01"): last night's.
        public var date: String
        public var list: [Tag]
        public init(date: String, list: [Tag]) { self.date = date; self.list = list }
    }

    public var at: String
    public var date: String
    public var readiness: Readiness?
    public var battery: Battery?
    public var strain: Strain?
    public var habits: [Habit]
    public var waterMl: Double?
    public var canLog: Bool
    public var tags: Tags?

    enum CodingKeys: String, CodingKey { case at, date, readiness, battery, strain, habits, tags, waterMl = "water_ml", canLog = "can_log" }

    public init(at: String, date: String, readiness: Readiness? = nil, battery: Battery? = nil, strain: Strain? = nil, habits: [Habit] = [],
                waterMl: Double? = nil, canLog: Bool = true, tags: Tags? = nil) {
        self.at = at; self.date = date; self.readiness = readiness; self.battery = battery; self.strain = strain
        self.habits = habits; self.waterMl = waterMl; self.canLog = canLog; self.tags = tags
    }

    public var habitsLeft: Int { habits.filter { !$0.done }.count }
    public var habitsDone: Int { habits.count - habitsLeft }

    /// "All done", "1 left", "3 left"; nil with none today.
    public var habitsLine: String? {
        guard !habits.isEmpty else { return nil }
        return habitsLeft == 0 ? "All done" : "\(habitsLeft) left"
    }

    public var waterLine: String { Self.water(waterMl ?? 0) }

    /// "750 ml", "1.25 L".
    public static func water(_ ml: Double) -> String {
        guard ml >= 1000 else { return "\(Int(ml.rounded())) ml" }
        let hundredths = Int((ml / 10).rounded())
        let (whole, part) = (hundredths / 100, hundredths % 100)
        if part == 0 { return "\(whole) L" }
        return part % 10 == 0 ? "\(whole).\(part / 10) L" : "\(whole).\(String(format: "%02d", part)) L"
    }

    public var updated: Date? { Glance.date(at) }

    /// Yesterday's numbers never pass for today's: nil once the day has changed.
    public func on(_ now: Date, calendar: Calendar = .current) -> WristFace? { date == Self.day(now, calendar: calendar) ? self : nil }

    /// What the face draws, so it's only redrawn (watchOS limits how often) when one of these changes.
    public var drawn: [String] {
        func whole(_ n: Double?) -> String { n.map { String(Int($0.rounded())) } ?? "-" }
        return [date, whole(readiness?.score), whole(battery?.now), strain.map { Glance.number($0.today) } ?? "-", "\(habitsDone)/\(habits.count)"]
    }

    public static func day(_ now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// With a tap counted in, before SirisOS has it. One about another day changes nothing here.
    public func applying(_ tap: WristTap) -> WristFace {
        var out = self
        switch tap.kind {
        case .habit:
            guard tap.date == date, let i = habits.firstIndex(where: { $0.id == tap.item }) else { return self }
            out.habits[i].done = tap.on
        case .water:
            guard tap.date == date else { return self }
            out.waterMl = max(0, (waterMl ?? 0) + Double(tap.amount))
        case .tag:
            guard tap.date == tags?.date, let i = tags?.list.firstIndex(where: { $0.key == tap.item }) else { return self }
            out.tags?.list[i].on = tap.on
            out.tags?.list[i].fromHealth = false
        }
        return out
    }
}

/// One tap on the Watch. It keeps its id wherever it goes, so SirisOS counts it once however often it's sent.
public struct WristTap: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case habit, water, tag }

    public var id: String
    public var kind: Kind
    /// The day it was tapped; for a tag, the evening it's about.
    public var date: String
    public var item: String
    public var on: Bool
    public var amount: Int

    public init(id: String = UUID().uuidString, kind: Kind, date: String, item: String = "", on: Bool = true, amount: Int = 0) {
        self.id = id; self.kind = kind; self.date = date; self.item = item; self.on = on; self.amount = amount
    }
}

/// The Watch's own copy: what SirisOS last said, and the taps it hasn't got yet on top.
public struct WristState: Codable, Equatable, Sendable {
    public private(set) var face: WristFace?
    public private(set) var waiting: [WristTap] = []

    public init(face: WristFace? = nil) { self.face = face }

    /// What to show.
    public var shown: WristFace? { face.map { waiting.reduce($0) { $0.applying($1) } } }

    public mutating func tapped(_ tap: WristTap) { waiting.append(tap) }

    /// SirisOS has it, or said no to it (then it goes, and so does what it changed here).
    public mutating func settled(_ id: String, taken: Bool) {
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return }
        let tap = waiting.remove(at: i)
        if taken { face = face?.applying(tap) }
    }

    /// A newer face from SirisOS, and the taps the iPhone has dealt with. An older one that arrives late is ignored.
    public mutating func received(_ new: WristFace?, handled: [String] = []) {
        let keep = waiting.filter { !handled.contains($0.id) }
        if let new, (new.updated ?? .distantFuture) >= (face?.updated ?? .distantPast) {
            face = new
            waiting = keep
        } else {
            for tap in waiting where handled.contains(tap.id) { face = face?.applying(tap) }
            waiting = keep
        }
    }

    /// A tap that never got through in three days isn't going to.
    public mutating func tidy(now: Date, calendar: Calendar = .current) {
        let oldest = WristFace.day(now.addingTimeInterval(-4 * 86_400), calendar: calendar)
        waiting.removeAll { $0.date < oldest }
    }
}

/// Something said to SirisAI from the Watch, as the iPhone is asked to carry it: a question, a look for its answer, or
/// yes or no to what SirisAI wants to do.
public struct WristAsk: Codable, Equatable, Sendable {
    public var id: String
    public var text: String?
    public var conversation: String?
    public var yes: Bool?
    public var pin: String?

    public static func question(_ text: String, id: String = UUID().uuidString, conversation: String? = nil) -> WristAsk {
        WristAsk(id: id, text: text, conversation: conversation)
    }
    public static func look(_ id: String) -> WristAsk { WristAsk(id: id) }
    public static func answer(_ id: String, yes: Bool, pin: String? = nil) -> WristAsk { WristAsk(id: id, yes: yes, pin: pin) }

    init(id: String, text: String? = nil, conversation: String? = nil, yes: Bool? = nil, pin: String? = nil) {
        self.id = id; self.text = text; self.conversation = conversation; self.yes = yes; self.pin = pin
    }
}

public struct WristAnswer: Codable, Equatable, Sendable {
    public struct Confirm: Codable, Equatable, Sendable {
        public var title: String
        public var details: String
        public var needs: String?
        public var note: String
        public var needsPIN: Bool { needs == "pin" }
    }

    public var id: String
    public var done: Bool
    public var conversationID: String?
    public var say: String
    public var error: String?
    public var confirm: Confirm?

    enum CodingKeys: String, CodingKey { case id, done, say, error, confirm, conversationID = "conversation_id" }
}

/// Carries a question to its answer, through the iPhone. Asking again after a lost reply is safe (SirisOS knows the id);
/// a yes is never sent twice by itself: after a lost reply it only looks at what happened.
public struct WristTalk: Sendable {
    public static let looks = 14  // about 3 minutes of SirisAI thinking
    let send: @Sendable (WristAsk) async throws -> WristAnswer
    let pause: @Sendable () async -> Void

    public init(pause: @escaping @Sendable () async -> Void = { try? await Task.sleep(nanoseconds: 1_500_000_000) },
                send: @escaping @Sendable (WristAsk) async throws -> WristAnswer) {
        self.send = send
        self.pause = pause
    }

    public func run(_ first: WristAsk) async throws -> WristAnswer {
        var next = first
        var lost = 0
        for _ in 0..<Self.looks {
            try Task.checkCancellation()
            do {
                let a = try await send(next)
                if a.done { return a }
                lost = 0
                next = .look(first.id)
            } catch let problem as WristProblem where problem.worthAnotherGo && lost < 3 {
                lost += 1
                if first.yes != nil { next = .look(first.id) }
                await pause()
            }
        }
        throw WristProblem(text: "SirisAI is taking a while. Its answer will be in SirisOS on your iPhone.", worthAnotherGo: false)
    }
}

public struct WristProblem: Error, Equatable, LocalizedError {
    public var text: String
    /// The line dropped, rather than SirisOS saying no.
    public var worthAnotherGo: Bool
    public var errorDescription: String? { text }

    public init(text: String, worthAnotherGo: Bool) { self.text = text; self.worthAnotherGo = worthAnotherGo }

    public static let noPhone = WristProblem(text: "Your iPhone isn't in reach.", worthAnotherGo: true)
}

/// Taps the iPhone is holding until SirisOS can be reached. Kept as a file, in order.
public actor WristOutbox {
    public struct Settled: Equatable, Sendable {
        public var id: String
        /// Why SirisOS said no, or nil when it has it.
        public var refused: String?
    }

    private let file: URL
    private var doc: Doc

    private struct Doc: Codable {
        var waiting: [WristTap] = []
        var handled: [String] = []
    }

    public init(file: URL) {
        self.file = file
        doc = (try? JSONDecoder().decode(Doc.self, from: Data(contentsOf: file))) ?? Doc()
    }

    public static func standard() -> WristOutbox {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return WristOutbox(file: dir.appendingPathComponent("wrist-outbox.json"))
    }

    public var waiting: [WristTap] { doc.waiting }
    /// The last taps dealt with, for the Watch to stop waiting on.
    public var handled: [String] { doc.handled }

    public func add(_ tap: WristTap) {
        guard !doc.handled.contains(tap.id), !doc.waiting.contains(where: { $0.id == tap.id }) else { return }
        doc.waiting.append(tap)
        save()
    }

    /// Send what's waiting, oldest first. One SirisOS says no to is dropped with its reason; anything else stops here
    /// until next time.
    public func flush(using send: @Sendable (WristTap) async throws -> Void) async -> [Settled] {
        var out: [Settled] = []
        for tap in doc.waiting {
            var refused: String?
            do {
                try await send(tap)
            } catch let error as APIError {
                guard case let .server(status, detail) = error, (400..<500).contains(status), ![401, 404, 408, 429].contains(status)
                    || (status == 404 && detail.contains("habit")) else { break }
                refused = detail.isEmpty ? "SirisOS didn't take that." : detail
            } catch {
                break
            }
            doc.waiting.removeAll { $0.id == tap.id }
            doc.handled = Array((doc.handled.filter { $0 != tap.id } + [tap.id]).suffix(60))
            save()
            out.append(Settled(id: tap.id, refused: refused))
        }
        return out
    }

    private func save() { try? JSONEncoder().encode(doc).write(to: file, options: .atomic) }
}

private struct WristOK: Decodable { let ok: Bool }
private struct AskBody: Encodable { let id: String; let text: String; let conversation_id: String? }
private struct AnswerBody: Encodable { let yes: Bool; let pin: String? }

extension APIClient {
    public func wristFace() async throws -> WristFace { try await get("/api/v1/watch") }

    public func wristLog(_ tap: WristTap) async throws {
        let _: WristOK = try await post("/api/v1/watch/log", tap)
    }

    public func wristAsk(_ ask: WristAsk) async throws -> WristAnswer {
        // The id goes in the address, so it's only ever one of ours.
        guard UUID(uuidString: ask.id) != nil else { throw APIError.server(status: 422, detail: "That isn't a question.") }
        if let yes = ask.yes { return try await post("/api/v1/watch/ask/\(ask.id)/answer", AnswerBody(yes: yes, pin: ask.pin)) }
        if let text = ask.text { return try await post("/api/v1/watch/ask", AskBody(id: ask.id, text: text, conversation_id: ask.conversation)) }
        return try await get("/api/v1/watch/ask/\(ask.id)")
    }
}

/// The Watch's pages, and what each part of its face opens.
public enum WristPage: String, Hashable, Sendable, CaseIterable {
    case habits, water, tags, ask, workout

    public var url: URL { URL(string: "sirisos-watch://\(rawValue)")! }
    public static let home = URL(string: "sirisos-watch://home")!
    public init?(_ url: URL) {
        guard url.scheme == "sirisos-watch", let host = url.host else { return nil }
        self.init(rawValue: host)
    }
}

extension WatchMessage {
    /// The Watch's asks of the iPhone, each answered straight away: the face, a tap, or something for SirisAI.
    public static let wristFaceKey = "wrist.face"
    public static let wristTapKey = "wrist.tap"
    public static let wristAskKey = "wrist.ask"
    public static let wristWantsFaceKey = "wrist.wants"
    /// The iPhone's replies.
    public static let wristHandledKey = "wrist.handled"
    public static let wristErrorKey = "wrist.error"
    public static let wristRetryKey = "wrist.retry"
}

extension WristFace {
    /// Made-up numbers, for the watch face's gallery and the simulator.
    public static var sample: WristFace {
        let now = Date()
        return WristFace(at: ISO8601DateFormatter().string(from: now), date: WristFace.day(now), readiness: .init(score: 78, band: "Steady"),
                         battery: .init(now: 62, band: "Steady"), strain: .init(today: 8.4, target: [10, 14]),
                         habits: [.init(id: "1", name: "Meditate", done: true, streak: 12), .init(id: "2", name: "Stretch", done: false, streak: 3),
                                  .init(id: "3", name: "Read", done: false)],
                         waterMl: 750,
                         tags: .init(date: WristFace.day(now.addingTimeInterval(-86_400)), list: [
                            .init(key: "late_caffeine", label: "Late caffeine", on: false), .init(key: "late_screen", label: "Screen in bed", on: true),
                            .init(key: "warm_room", label: "Warm room", on: false), .init(key: "meditated", label: "Meditated", on: true, fromHealth: true),
                            .init(key: "late_meal", label: "Late meal", on: false, front: false)]))
    }
}

#if canImport(Security)
import Security

/// The last face, where the Watch app and its watch face can both read it: a Keychain group of their own on the Watch
/// (the two share nothing else without registering it with Apple), readable once the Watch has been unlocked.
public enum WristStore {
    private static var query: [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "com.siris.sirisos.wrist",
                                kSecAttrAccount as String: "face"]
        if let group = KeychainCredentialStore.sharedGroup { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    public static func load() -> WristFace? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(WristFace.self, from: data)
    }

    public static func save(_ face: WristFace) {
        guard let data = try? JSONEncoder().encode(face) else { return }
        let values: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, values as CFDictionary) == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
#endif
