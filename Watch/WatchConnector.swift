import Foundation
import WatchConnectivity
import SirisKit

/// The Watch's side of the link: today's plan arrives from the iPhone, finished workouts go back.
/// The Watch never talks to SirisOS itself, so it needs no key and works with no signal at the gym. 0.31.0: SirisOS's own
/// screens ask the iPhone too (`ask`), and a tap it can't take waits for it (`queue`).
final class WatchConnector: NSObject, WCSessionDelegate {
    var onContext: ((GymPlan?, String?) -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Queued by the system and delivered when the iPhone is reachable, even after the Watch app closes.
    func send(_ workout: GymSession) {
        guard let data = WatchMessage.encode(workout) else { return }
        WCSession.default.transferUserInfo([WatchMessage.sessionKey: data])
    }

    /// The workout as it happens, to the iPhone's live screen (0.4.0). Only while the iPhone is reachable: a live
    /// update that can't go now is out of date by the next one, so nothing is queued.
    func sendLive(_ message: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    /// 0.31.0: SirisOS's numbers, sent by the iPhone without being asked.
    var onWrist: (([String: Any]) -> Void)?

    /// 0.31.0: ask the iPhone for something and wait for its answer. Just after the app opens the iPhone can take a
    /// moment to come into reach.
    func ask(_ message: [String: Any]) async throws -> [String: Any] {
        guard WCSession.isSupported() else { throw WristProblem.noPhone }
        for _ in 0..<12 where !(WCSession.default.activationState == .activated && WCSession.default.isReachable) {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { throw WristProblem.noPhone }
        let reply: [String: Any] = try await withCheckedThrowingContinuation { waiting in
            WCSession.default.sendMessage(message, replyHandler: { waiting.resume(returning: $0) },
                                          errorHandler: { _ in waiting.resume(throwing: WristProblem.noPhone) })
        }
        return reply
    }

    /// 0.31.0: a tap the iPhone can't take now: watchOS keeps it and delivers it when it can, even after the app closes.
    func queue(_ tap: WristTap) {
        guard WCSession.isSupported(), let data = WatchMessage.encode(tap) else { return }
        WCSession.default.transferUserInfo([WatchMessage.wristTapKey: data])
    }

    var onReachable: (() -> Void)?
    /// 0.5.0: from the iPhone: the workout as SirisOS has it (started or changed on the phone), or "it's over".
    var onRemote: (([String: Any]) -> Void)?

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        onRemote?(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if userInfo[WatchMessage.wristFaceKey] != nil { onWrist?(userInfo); return }  // 0.31.0: new numbers for the watch face
        onRemote?(userInfo)
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { onReachable?() }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        if !context.isEmpty { deliver(context) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }

    private func deliver(_ context: [String: Any]) {
        if context[WatchMessage.wristFaceKey] != nil { onWrist?(context) }  // 0.31.0
        guard context[WatchMessage.unitKey] != nil else { return }  // no plan has been sent yet
        onContext?(WatchMessage.decode(GymPlan.self, context[WatchMessage.planKey]), context[WatchMessage.unitKey] as? String)
    }
}
