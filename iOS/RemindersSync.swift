import EventKit
import Foundation
import SirisKit
import SwiftUI
import UIKit

/// Apple Reminders as SirisOS's task list (0.28.0, SirisOS 12.91).
///
/// Everything in Reminders goes to SirisOS, and SirisOS says what to change: add a task made there, tick one ticked there,
/// a new date. Then everything is sent again, until there's nothing left to do. SirisOS works out what changed and where;
/// this only reads and writes. It runs when the app opens, when Reminders changes while the app's running, when a task
/// changes on SirisOS's page, when SirisOS wakes the app, and in the background when iOS allows.
@MainActor
final class RemindersSync: ObservableObject {
    static let shared = RemindersSync()

    @Published private(set) var connected: Bool
    @Published private(set) var syncing = false
    @Published private(set) var lastSynced: Date?
    @Published private(set) var lastResult: String?
    /// Another iPhone already does it.
    @Published private(set) var other: String?

    private let store = EKEventStore()
    private let api = APIClient(store: KeychainCredentialStore())
    private let defaults = UserDefaults.standard
    private var again = false
    private var soon: Task<Void, Never>?
    private var watching = false
    private static let most = 12
    private var refreshed = Date.distantPast

    private init() {
        connected = defaults.bool(forKey: "reminders.connected")
        lastSynced = defaults.object(forKey: "reminders.lastSynced") as? Date
        lastResult = defaults.string(forKey: "reminders.lastResult")
    }

    private static var allowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// Reminder → the task it was made for: this phone's own note, in case iCloud drops the reminder's link.
    private var made: [String: String] {
        get { defaults.dictionary(forKey: "reminders.made") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "reminders.made") }
    }

    // MARK: Connecting

    /// At launch: listen for changes in Reminders.
    func start() {
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            Task { @MainActor in RemindersSync.shared.lookSoon() }
        }
    }

    /// Ask once by itself, if iOS never has and SirisOS (12.91 or later) hasn't been connected or undone.
    func askOnce() async {
        guard !connected, !defaults.bool(forKey: "reminders.asked"), await api.isPaired,
              EKEventStore.authorizationStatus(for: .reminder) == .notDetermined,
              UIApplication.shared.applicationState == .active,
              let status = try? await api.remindersStatus(), status.state == "new" else { return }
        await connect()
    }

    func connect(takeOver: Bool = false) async {
        defaults.set(true, forKey: "reminders.asked")
        do {
            guard try await store.requestFullAccessToReminders() else {
                say("SirisOS isn't allowed to use Reminders. Turn it on in iOS Settings → Apps → SirisOS → Reminders.")
                return
            }
        } catch {
            say("Couldn't ask for Reminders: \(error.localizedDescription)")
            return
        }
        store.reset()  // what was read before being allowed is empty
        await run(connect: true, takeOver: takeOver)
    }

    // MARK: Syncing

    /// Something may have changed: a few at once make one sync.
    func lookSoon() {
        guard connected else { return }
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    func sync() async {
        guard connected else { return }
        await run()
    }

    /// In the background: iOS may stop the app at any moment, so ask for the time to finish.
    func syncInBackground() async {
        guard connected else { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Reminders to SirisOS")
        await run()
        UIApplication.shared.endBackgroundTask(task)
    }

    private func run(connect: Bool = false, takeOver: Bool = false) async {
        guard await api.isPaired else { return }
        guard !syncing else { again = true; return }
        guard Self.allowed else {
            if connected { await api.remindersLost() }
            say("SirisOS isn't allowed to use Reminders. Turn it on in iOS Settings → Apps → SirisOS → Reminders.")
            return
        }
        syncing = true
        defer { syncing = false }
        repeat {
            again = false
            do {
                try await rounds(connect: connect, takeOver: takeOver)
            } catch is CancellationError {
                return
            } catch APIError.server(status: 404, detail: _), APIError.server(status: 405, detail: _) {
                say("This needs SirisOS 12.91. Update the server first.")
                return
            } catch {
                say("Didn't sync: \(error.localizedDescription)")
                return
            }
        } while again && connected
    }

    private func rounds(connect: Bool, takeOver: Bool) async throws {
        var start = connect
        var take = takeOver
        var results: [RemindersResult] = []
        var changed = 0
        if Date().timeIntervalSince(refreshed) > 300 {  // ask iCloud for what's new; not each time, as that can itself say "changed"
            refreshed = Date()
            store.refreshSourcesIfNecessary()
        }
        for _ in 0..<Self.most {
            var snapshot = try await read()
            snapshot.results = results
            snapshot.connect = start
            snapshot.take_over = take
            let reply = try await api.syncReminders(snapshot)
            take = false
            guard reply.connected || !reply.ops.isEmpty else {
                switch reply.reason {
                case "new" where connected && !start:  // a restored SirisOS has forgotten: start again, it knows its own by their marks
                    start = true
                    continue
                case "other":
                    other = reply.other ?? "Another iPhone"
                    set(connected: false)
                    say("\(other ?? "Another iPhone") already does this.")
                case "empty":
                    say("Reminders didn't show any lists. Open the Reminders app once, then try again.")
                default:
                    set(connected: false)
                    say("SirisOS is using its own task list.")
                }
                return
            }
            start = false
            other = nil
            if reply.connected { set(connected: true) }
            if reply.ops.isEmpty {
                lastSynced = Date()
                defaults.set(lastSynced, forKey: "reminders.lastSynced")
                let held = reply.held ?? 0
                say(held > 0 ? "\(held) reminders went at once. SirisOS kept them: see Tasks."
                    : "\(reply.tasks ?? 0) tasks in step" + (changed > 0 ? ", \(changed) changed here." : "."))
                return
            }
            results = reply.ops.map(apply)
            changed += results.filter(\.ok).count
        }
        say("Still catching up. It carries on next time.")
    }

    private func set(connected now: Bool) {
        connected = now
        defaults.set(now, forKey: "reminders.connected")
    }

    private func say(_ text: String) {
        lastResult = text
        defaults.set(text, forKey: "reminders.lastResult")
    }

    // MARK: Reading

    struct Unreadable: LocalizedError {
        var errorDescription: String? { "iOS couldn't read Reminders just now." }
    }

    /// Every list and everything still to do, and what was ticked lately (from before the last sync, two weeks at least).
    private func read() async throws -> RemindersSnapshot {
        let main = store.defaultCalendarForNewReminders()?.calendarIdentifier
        let lists = store.calendars(for: .reminder).map { RemindersList(id: $0.calendarIdentifier, name: $0.title, isDefault: $0.calendarIdentifier == main) }
        let now = Date()
        let day: TimeInterval = 86_400
        let since = max(now.addingTimeInterval(-365 * day), min(now.addingTimeInterval(-14 * day), (lastSynced ?? now).addingTimeInterval(-2 * day)))
        let marks = made
        let open = try await fetch(store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil), marks)
        let done = try await fetch(store.predicateForCompletedReminders(withCompletionDateStarting: since, ending: nil, calendars: nil), marks)
        // Ticked between the two reads: in both, and it's done.
        let ticked = Set(done.map(\.id))
        return RemindersSnapshot(lists: lists, reminders: open.filter { !ticked.contains($0.id) } + done)
    }

    /// Nil from iOS is a failure, never "nothing there".
    private func fetch(_ predicate: NSPredicate, _ marks: [String: String]) async throws -> [RemindersItem] {
        let found: [RemindersItem]? = await withCheckedContinuation { done in
            store.fetchReminders(matching: predicate) { @Sendable reminders in  // not on the main thread
                done.resume(returning: reminders.map { $0.map { Self.item($0, marks) } })
            }
        }
        guard let found else { throw Unreadable() }
        return found
    }

    nonisolated private static func item(_ r: EKReminder, _ marks: [String: String]) -> RemindersItem {
        let at = ReminderDay.read(r.dueDateComponents)
        let id = r.calendarItemIdentifier
        return RemindersItem(id: id, ext: r.calendarItemExternalIdentifier, list: r.calendar?.calendarIdentifier ?? "",
                             title: String((r.title ?? "").prefix(4000)), notes: String((r.notes ?? "").prefix(20_000)), due: at.due, time: at.time,
                             repeats: repeats(r), done: r.isCompleted, doneAt: r.completionDate, mark: ReminderMark.task(r.url) ?? marks[id])
    }

    nonisolated private static func repeats(_ r: EKReminder) -> ReminderRepeat.Named {
        guard let rules = r.recurrenceRules, let rule = rules.first else { return .init(name: "none") }
        let frequency: ReminderRepeat.Frequency
        switch rule.frequency {
        case .daily: frequency = .daily
        case .weekly: frequency = .weekly
        case .monthly: frequency = .monthly
        case .yearly: frequency = .yearly
        @unknown default: frequency = .other
        }
        let days = rule.daysOfTheWeek ?? []
        let dueDay = r.dueDateComponents?.day
        let ownDay = (rule.daysOfTheMonth ?? []).allSatisfy { $0.intValue == dueDay }
        let more = rules.count > 1 || rule.recurrenceEnd != nil || !ownDay || days.contains { $0.weekNumber != 0 }
            || !(rule.monthsOfTheYear ?? []).isEmpty || !(rule.setPositions ?? []).isEmpty
        var weekday: Int?
        if var parts = r.dueDateComponents {
            let calendar = Calendar(identifier: .gregorian)
            parts.hour = 12
            parts.timeZone = calendar.timeZone
            weekday = calendar.date(from: parts).map { calendar.component(.weekday, from: $0) }
        }
        return ReminderRepeat(frequency, every: rule.interval, weekdays: days.map(\.dayOfTheWeek.rawValue), more: more).named(dueWeekday: weekday)
    }

    // MARK: Writing

    /// One change, saved straight away, so stopping part way leaves whole ones.
    private func apply(_ op: RemindersOp) -> RemindersResult {
        do {
            if op.kind == "create" { return try create(op) }
            guard let r = find(op) else { return RemindersResult(op, error: "It isn't in Reminders any more.") }
            switch op.kind {
            case "delete":
                try store.remove(r, commit: true)
                made[op.id ?? ""] = nil
                return RemindersResult(op)
            case "complete":
                if op.end { r.recurrenceRules = nil }
                r.isCompleted = true
            case "reopen":
                r.isCompleted = false
            case "change":
                if let title = op.title { r.title = title }
                write(op, to: r)
            default:
                return RemindersResult(op, error: "This app doesn't know how. Update it in TestFlight.")
            }
            try store.save(r, commit: true)
            return RemindersResult(op, id: r.calendarItemIdentifier, ext: r.calendarItemExternalIdentifier)
        } catch {
            store.reset()  // never leave half a change waiting to go with the next one
            return RemindersResult(op, error: error.localizedDescription)
        }
    }

    private func create(_ op: RemindersOp) throws -> RemindersResult {
        guard let list = store.defaultCalendarForNewReminders() else {
            return RemindersResult(op, error: "There's no default list. Choose one in iOS Settings → Apps → Reminders.")
        }
        let r = EKReminder(eventStore: store)
        r.calendar = list
        r.title = op.title ?? "Task"
        r.url = ReminderMark.url(op.task)
        write(op, to: r)
        try store.save(r, commit: true)
        made[r.calendarItemIdentifier] = op.task
        return RemindersResult(op, id: r.calendarItemIdentifier, ext: r.calendarItemExternalIdentifier)
    }

    private func find(_ op: RemindersOp) -> EKReminder? {
        if let id = op.id, let r = store.calendarItem(withIdentifier: id) as? EKReminder { return r }
        guard let ext = op.ext, !ext.isEmpty else { return nil }
        let same = store.calendarItems(withExternalIdentifier: ext).compactMap { $0 as? EKReminder }
        return same.first { !$0.isCompleted } ?? same.first
    }

    /// The notes, date, time and repeat that came with it; anything that didn't stays as it is.
    private func write(_ op: RemindersOp, to r: EKReminder) {
        switch op.notes {
        case .leave: break
        case .clear: r.notes = nil
        case .set(let text): r.notes = text.isEmpty ? nil : text
        }
        if op.due != .leave || op.time != .leave {
            let old = ReminderDay.read(r.dueDateComponents)
            let oldAlert = r.dueDateComponents.flatMap(Self.moment)
            let due = Self.value(op.due, else: old.due)
            let time = Self.value(op.time, else: old.time)
            let parts = due.flatMap { ReminderDay.parts(due: $0, time: time) }
            if parts == nil { r.recurrenceRules = nil }  // a repeat needs a date
            r.dueDateComponents = parts
            // The alert at its time moves with it. Others, like one for a place, stay.
            for alarm in r.alarms ?? [] where alarm.absoluteDate != nil && alarm.absoluteDate == oldAlert && old.time != nil { r.removeAlarm(alarm) }
            if parts?.hour != nil, let at = parts.flatMap(Self.moment), at > Date() {
                r.addAlarm(EKAlarm(absoluteDate: at))
            }
        }
        switch op.repeats {
        case .leave: break
        case .clear: r.recurrenceRules = nil
        case .set(let name):
            guard r.dueDateComponents != nil, let rule = ReminderRepeat.rule(name, everyDays: op.everyDays) else {
                r.recurrenceRules = nil
                break
            }
            r.recurrenceRules = [Self.rule(rule)]
        }
    }

    private static func moment(_ parts: DateComponents) -> Date? {
        parts.date ?? Calendar(identifier: .gregorian).date(from: parts)
    }

    private static func value(_ field: RemindersOp.Field<String>, else old: String?) -> String? {
        switch field {
        case .leave: return old
        case .clear: return nil
        case .set(let text): return text
        }
    }

    private static func rule(_ r: ReminderRepeat) -> EKRecurrenceRule {
        let frequency: EKRecurrenceFrequency
        switch r.frequency {
        case .weekly: frequency = .weekly
        case .monthly: frequency = .monthly
        case .yearly: frequency = .yearly
        case .daily, .other: frequency = .daily
        }
        let days = r.weekdays.compactMap { EKWeekday(rawValue: $0) }.map { EKRecurrenceDayOfWeek($0) }
        guard !days.isEmpty else { return EKRecurrenceRule(recurrenceWith: frequency, interval: r.interval, end: nil) }
        return EKRecurrenceRule(recurrenceWith: frequency, interval: r.interval, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil,
                                weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
    }
}

/// 0.28.0: in Settings.
struct RemindersSection: View {
    @ObservedObject var reminders = RemindersSync.shared

    var body: some View {
        Section {
            if reminders.connected {
                if let last = reminders.lastSynced {
                    LabeledContent("Last synced", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                Button(reminders.syncing ? "Syncing…" : "Sync now") { Task { await reminders.sync() } }
                    .disabled(reminders.syncing)
            } else if let other = reminders.other {
                Button("Use this iPhone instead of \(other)") { Task { await reminders.connect(takeOver: true) } }
                    .disabled(reminders.syncing)
            } else {
                Button(reminders.syncing ? "Connecting…" : "Use Reminders as my task list") { Task { await reminders.connect() } }
                    .disabled(reminders.syncing)
            }
            if let result = reminders.lastResult { Text(result).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Apple Reminders")
        } footer: {
            Text("SirisOS's open tasks are copied into your default list once, and all your lists show in SirisOS's Tasks. Tick or add in either place and it's done in both. Reminders gives the alerts. To check the move or undo it, open Tasks in SirisOS.")
        }
    }
}
