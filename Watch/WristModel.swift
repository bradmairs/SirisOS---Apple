import SwiftUI
import WatchKit
import WidgetKit
import SirisKit

/// 0.31.0: SirisOS on the Watch: its numbers, the taps made here, and the talk with SirisAI, all through the iPhone.
@MainActor
final class WristModel: ObservableObject {
    static let shared = WristModel()

    struct Line: Identifiable, Equatable {
        let id = UUID()
        let mine: Bool
        let text: String
    }

    @Published private(set) var state = WristState() { didSet { keep() } }
    @Published private(set) var problem: String?
    @Published private(set) var refreshing = false
    /// The pages open on top of the home screen.
    @Published var path: [WristPage] = []

    @Published private(set) var lines: [Line] = []
    @Published private(set) var thinking = false
    @Published private(set) var confirm: WristAnswer.Confirm?
    private var askID: String?
    private var conversation: (id: String, at: Date)?
    /// Water added since the page opened, to take back.
    @Published private(set) var lastWater: Int?

    private var connector: WatchConnector { WatchModel.shared.connector }
    private let defaults = UserDefaults.standard
    private var taps = 0
    private var lastRefresh = Date.distantPast

    private init() {
        state = WatchMessage.decode(WristState.self, defaults.data(forKey: "wrist")) ?? WristState()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-WristPreview") { state = WristState(face: .sample) }
        #endif
    }

    /// Today's numbers, or nil when the last ones are from another day.
    var today: WristFace? { state.shown?.on(Date()) }
    /// What was last known, whatever the day: last night's tags say which evening they're for.
    var tags: WristFace.Tags? { today?.tags }

    private func keep() {
        defaults.set(WatchMessage.encode(state), forKey: "wrist")
        guard let face = state.shown else { return }
        let before = WristStore.load()
        WristStore.save(face)
        if before?.drawn != face.drawn { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// Sent by the iPhone, or its answer.
    func received(_ message: [String: Any]) {
        state.received(WatchMessage.decode(WristFace.self, message[WatchMessage.wristFaceKey]),
                       handled: message[WatchMessage.wristHandledKey] as? [String] ?? [])
    }

    /// The app is open: fetch what's new, unless it just was.
    func refresh(force: Bool = false) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-WristPreview") { return }
        #endif
        guard !refreshing, force || today == nil || Date().timeIntervalSince(lastRefresh) > 60 else { return }
        refreshing = true
        defer { refreshing = false }
        state.tidy(now: Date())
        for _ in 0..<2 {
            let before = taps
            do {
                let reply = try await carry([WatchMessage.wristWantsFaceKey: true])
                guard before == taps else { continue }  // tapped meanwhile: this may be from before it
                received(reply)
                lastRefresh = Date()
                problem = nil
            } catch {
                problem = error.localizedDescription
            }
            return
        }
    }

    /// To the iPhone and back. What SirisOS or the iPhone said no to is thrown, in its own words.
    private func carry(_ message: [String: Any]) async throws -> [String: Any] {
        let reply = try await connector.ask(message)
        if let why = reply[WatchMessage.wristErrorKey] as? String, reply[WatchMessage.wristHandledKey] == nil {
            throw WristProblem(text: why, worthAnotherGo: reply[WatchMessage.wristRetryKey] as? Bool ?? false)
        }
        return reply
    }

    // MARK: Logging

    func toggle(_ habit: WristFace.Habit) {
        guard let face = today else { return }
        tap(WristTap(kind: .habit, date: face.date, item: habit.id, on: !habit.done))
    }

    func toggle(_ tag: WristFace.Tag) {
        guard let tags else { return }
        tap(WristTap(kind: .tag, date: tags.date, item: tag.key, on: !tag.on))
    }

    func water(_ ml: Int) {
        guard let face = today else { return }
        lastWater = ml > 0 ? ml : nil
        tap(WristTap(kind: .water, date: face.date, amount: ml))
    }

    func forgetLastWater() { lastWater = nil }

    /// It shows at once, and goes to SirisOS behind it. Out of the iPhone's reach it waits, and still counts once.
    private func tap(_ tap: WristTap) {
        WKInterfaceDevice.current().play(.click)
        taps += 1
        state.tapped(tap)
        problem = nil
        Task { @MainActor in
            guard let data = WatchMessage.encode(tap) else { return }
            do {
                let reply = try await carry([WatchMessage.wristTapKey: data])
                let handled = reply[WatchMessage.wristHandledKey] as? [String] ?? []
                if let refused = reply[WatchMessage.wristErrorKey] as? String {
                    state.settled(tap.id, taken: false)
                    problem = refused
                    WKInterfaceDevice.current().play(.failure)
                } else if handled.contains(tap.id) {
                    state.settled(tap.id, taken: true)
                }  // else the iPhone has it, and sends it on when SirisOS can be reached
            } catch {
                connector.queue(tap)
            }
        }
    }

    // MARK: SirisAI

    func ask(_ text: String) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !thinking else { return }
        confirm = nil
        lines.append(Line(mine: true, text: said))
        // A follow-up within ten minutes carries on the same conversation, as Ask Siris does.
        let carryOn = conversation.flatMap { Date().timeIntervalSince($0.at) < 600 ? $0.id : nil }
        talk(.question(said, conversation: carryOn))
    }

    /// Yes or no to what SirisAI wants to do. The PIN goes with this one answer and isn't kept.
    func answer(yes: Bool, pin: String? = nil) {
        guard let askID, confirm != nil, !thinking else { return }
        confirm = nil
        talk(.answer(askID, yes: yes, pin: pin))
    }

    private func talk(_ ask: WristAsk) {
        askID = ask.id
        thinking = true
        Task { @MainActor in
            defer { thinking = false }
            do {
                let a = try await WristTalk(send: { try await WristModel.shared.send($0) }).run(ask)
                if let id = a.conversationID { conversation = (id, Date()) }
                if !a.say.isEmpty { lines.append(Line(mine: false, text: a.say)) }
                if let error = a.error { lines.append(Line(mine: false, text: error)) }
                confirm = a.confirm
                WKInterfaceDevice.current().play(a.error == nil ? .success : .failure)
                if ask.yes == true || a.error == nil { Task { await refresh(force: true) } }  // it may have ticked or logged something
            } catch {
                lines.append(Line(mine: false, text: error.localizedDescription))
                WKInterfaceDevice.current().play(.failure)
            }
        }
    }

    private func send(_ ask: WristAsk) async throws -> WristAnswer {
        guard let data = WatchMessage.encode(ask) else { throw WristProblem(text: "That couldn't be sent.", worthAnotherGo: false) }
        let reply = try await carry([WatchMessage.wristAskKey: data])
        guard let answer = WatchMessage.decode(WristAnswer.self, reply[WatchMessage.wristAskKey]) else {
            throw WristProblem(text: "SirisOS's answer couldn't be read.", worthAnotherGo: false)
        }
        return answer
    }

    func newChat() {
        guard !thinking else { return }
        lines = []
        confirm = nil
        conversation = nil
    }
}
