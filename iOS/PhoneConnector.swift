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
        // 0.31.0: the plan and SirisOS's face share the one context, so each keeps the other's part.
        var context = WCSession.isSupported() ? WCSession.default.applicationContext : [:]
        context[WatchMessage.unitKey] = unit
        context["sentAt"] = Date().timeIntervalSince1970
        context[WatchMessage.planKey] = plan.flatMap { WatchMessage.encode($0) }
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
            var all = session.applicationContext
            if context[WatchMessage.planKey] == nil { all[WatchMessage.planKey] = nil }  // no plan today
            all.merge(context) { _, new in new }
            try? session.updateApplicationContext(all)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()  // the Watch was swapped: talk to the new one
    }

    /// 0.31.0: SirisOS's numbers for the Watch. `redraw` also wakes the watch face, which watchOS allows 50 times a day.
    func sendWrist(_ message: [String: Any], redraw: Bool) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        var context = WCSession.default.applicationContext
        context.merge(message) { _, new in new }
        context["sentAt"] = Date().timeIntervalSince1970
        try? WCSession.default.updateApplicationContext(context)
        if redraw, WCSession.default.isComplicationEnabled, WCSession.default.remainingComplicationUserInfoTransfers > 0 {
            WCSession.default.transferCurrentComplicationUserInfo(message)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        onLive?(message)
    }

    /// 0.31.0: the Watch's screens ask for something and wait for the answer.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in WristSync.shared.handle(message, reply: replyHandler) }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let tap = WatchMessage.decode(WristTap.self, userInfo[WatchMessage.wristTapKey]) {  // 0.31.0
            Task { @MainActor in WristSync.shared.queued(tap) }
            return
        }
        guard let workout = WatchMessage.decode(GymSession.self, userInfo[WatchMessage.sessionKey]) else { return }
        onSession?(workout)
    }
}
