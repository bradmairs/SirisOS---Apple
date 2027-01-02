import SirisKit
import UIKit
import WatchConnectivity

/// 0.31.0: SirisOS on the Watch. The Watch asks this iPhone, which asks SirisOS, and iOS starts the app in the background
/// for it when it has to. Each ask is answered within iOS's background time (SirisOS never holds one longer than 15 s).
@MainActor
final class WristSync {
    static let shared = WristSync()

    private let api = AppModel.shared.api
    private let outbox = WristOutbox.standard()
    private var tail: Task<Void, Never>?
    private var drawn: [String]?
    private var lastSent = Date.distantPast

    private var hasWatch: Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return false }
        return WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
    }

    /// Something from the Watch, and its answer.
    func handle(_ message: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            let task = UIApplication.shared.beginBackgroundTask(withName: "SirisOS on the Watch")
            reply(await answer(message))
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private func answer(_ message: [String: Any]) async -> [String: Any] {
        guard await api.isPaired else { return refuse("Open SirisOS on your iPhone and pair it first.") }
        do {
            if let tap = WatchMessage.decode(WristTap.self, message[WatchMessage.wristTapKey]) { return await take(tap) }
            if let ask = WatchMessage.decode(WristAsk.self, message[WatchMessage.wristAskKey]) {
                guard let data = WatchMessage.encode(try await api.wristAsk(ask)) else { return refuse("SirisOS's answer couldn't be read.") }
                return [WatchMessage.wristAskKey: data]
            }
            if message[WatchMessage.wristWantsFaceKey] != nil {
                _ = await flush()
                return await reply(with: try await face())
            }
            return refuse("Update SirisOS on your iPhone.")
        } catch let error as APIError {
            switch error {
            case .offline: return refuse("Your iPhone can't reach SirisOS. Away from home, connect your VPN.", retry: true)
            case .server(status: 404, detail: "Not Found"): return refuse("Update SirisOS on your server first.")
            default: return refuse(error.localizedDescription)
            }
        } catch {
            return refuse(error.localizedDescription, retry: true)
        }
    }

    private func refuse(_ why: String, retry: Bool = false) -> [String: Any] {
        [WatchMessage.wristErrorKey: why, WatchMessage.wristRetryKey: retry]
    }

    /// A tap: kept here first, then sent, so it's safe from now on whatever the network does.
    private func take(_ tap: WristTap) async -> [String: Any] {
        await outbox.add(tap)
        let refused = await flush().first { $0.id == tap.id }?.refused
        var out: [String: Any] = [WatchMessage.wristHandledKey: await outbox.handled]
        if let refused { out[WatchMessage.wristErrorKey] = refused }
        return out
    }

    /// A tap that came while the iPhone was out of reach: queued by watchOS, delivered later.
    func queued(_ tap: WristTap) {
        Task { @MainActor in
            let task = UIApplication.shared.beginBackgroundTask(withName: "SirisOS on the Watch")
            await outbox.add(tap)
            await push(force: true)
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// Leaving the app: a habit ticked in it shows on the Watch too.
    func leaving() async {
        let task = UIApplication.shared.beginBackgroundTask(withName: "SirisOS on the Watch")
        await push(force: true)
        UIApplication.shared.endBackgroundTask(task)
    }

    /// What's waiting goes to SirisOS, one lot at a time.
    private func flush() async -> [WristOutbox.Settled] {
        let before = tail
        let api = self.api, outbox = self.outbox
        let work = Task { () -> [WristOutbox.Settled] in
            await before?.value
            return await outbox.flush { try await api.wristLog($0) }
        }
        tail = Task { _ = await work.value }
        return await work.value
    }

    private func face() async throws -> WristFace { try await api.wristFace() }

    private func reply(with face: WristFace) async -> [String: Any] {
        drawn = face.drawn
        lastSent = Date()
        var out: [String: Any] = [WatchMessage.wristHandledKey: await outbox.handled]
        if let data = WatchMessage.encode(face) { out[WatchMessage.wristFaceKey] = data }
        return out
    }

    /// The latest to the Watch and its face, without being asked: when this app opens or closes, when iOS refreshes it
    /// in the background, and after Apple Health brings something new. At most every ten minutes unless `force`.
    func push(force: Bool = false) async {
        guard hasWatch, await api.isPaired else { return }
        if !force, Date().timeIntervalSince(lastSent) < 10 * 60 { return }
        _ = await flush()
        guard let new = try? await face() else { return }
        let changed = new.drawn != drawn
        let message = await reply(with: new)
        AppModel.shared.watch.sendWrist(message, redraw: changed)
    }
}
