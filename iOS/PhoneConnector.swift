import Foundation
import WatchConnectivity
import SirisKit

/// The iPhone's side of the Watch link: today's plan goes to the Watch as its application
/// context (the latest one wins), and finished workouts come back as user info (queued, and
/// delivered even if the iPhone app wasn't open).
final class PhoneConnector: NSObject, WCSessionDelegate {
    var onSession: ((GymSession) -> Void)?
    /// 0.4.0: the workout as it happens on the Watch, and its heart rate (see `LiveWorkoutFeed`).
    var onLive: (([String: Any]) -> Void)?
    private var waitingContext: [String: Any]?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(plan: GymPlan?, unit: String) {
        var context: [String: Any] = [WatchMessage.unitKey: unit, "sentAt": Date().timeIntervalSince1970]
        if let plan, let data = WatchMessage.encode(plan) { context[WatchMessage.planKey] = data }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            waitingContext = context
            return
        }
        try? WCSession.default.updateApplicationContext(context)
    }

    /// 0.5.0: to the Watch now, if it's in reach. "It's over" is queued otherwise, so the Watch hears when it's back.
    func send(_ message: [String: Any], queueIfUnreachable: Bool = true) {
        guard !message.isEmpty, WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil) { _ in
                if queueIfUnreachable, message[WatchMessage.endKey] != nil { WCSession.default.transferUserInfo(message) }
            }
        } else if queueIfUnreachable, message[WatchMessage.endKey] != nil {
            WCSession.default.transferUserInfo(message)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated, let context = waitingContext {
            waitingContext = nil
            try? session.updateApplicationContext(context)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()  // the Watch was swapped: talk to the new one
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        onLive?(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let workout = WatchMessage.decode(GymSession.self, userInfo[WatchMessage.sessionKey]) else { return }
        onSession?(workout)
    }
}
