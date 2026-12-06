import Foundation
import WatchConnectivity
import SirisKit

/// The Watch's side of the link: today's plan arrives from the iPhone, finished workouts go back.
/// The Watch never talks to SirisOS itself, so it needs no key and works with no signal at the gym.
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

    var onReachable: (() -> Void)?
    /// 0.5.0: from the iPhone: the workout as SirisOS has it (started or changed on the phone), or "it's over".
    var onRemote: (([String: Any]) -> Void)?

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        onRemote?(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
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
        onContext?(WatchMessage.decode(GymPlan.self, context[WatchMessage.planKey]), context[WatchMessage.unitKey] as? String)
    }
}
