import SwiftUI
import UIKit
import SirisKit

/// 0.26.0: shake the iPhone to undo the last thing you changed in SirisOS, from its 30 days of changes. It says what it is
/// and asks first, so a shake by accident changes nothing.
///
/// Not while you're typing (iOS's own shake undoes that), during a workout, or while SirisOS is locked. iOS's own switch,
/// Settings → Accessibility → Touch → Shake to Undo, turns this off too.
@MainActor
final class ShakeToUndo {
    static let shared = ShakeToUndo()
    static let shaken = Notification.Name("SirisOSShaken")
    static let setting = "shake.undo"

    private var typing = false
    /// When it asked, until it's answered. A question can go without an answer (its screen closed under it), so not for ever.
    private var askedAt: Date?

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ShakeToUndo.shared.typing = true }
        }
        center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ShakeToUndo.shared.typing = false }
        }
    }

    private var on: Bool { UserDefaults.standard.object(forKey: Self.setting) as? Bool ?? true }

    func shaken(_ model: AppModel) async {
        let lock = AppLock.shared
        guard on, UIAccessibility.isShakeToUndoEnabled, model.paired, !typing, askedAt.map({ Date().timeIntervalSince($0) > 60 }) ?? true, !(lock.enabled && lock.locked),
              model.live.workout == nil, model.web.tabs.path?.hasPrefix("/gym/workout") != true else { return }
        askedAt = Date()
        defer { askedAt = nil }
        do {
            guard let last = try await model.api.newestChange() else {
                await tell("Nothing to undo", "You haven't changed anything in the last 30 days.")
                return
            }
            guard await ask("Undo your last change?", last.question(), yes: "Undo") else { return }
            let said = try await model.api.undoNewest(last.id)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await model.tasks.load()  // SirisOS's own pages follow by themselves
            await tell("Undone", said)
        } catch is CancellationError {
            return
        } catch {
            await tell("Not undone", error.localizedDescription)
        }
    }

    private func tell(_ title: String, _ text: String) async { _ = await ask(title, text, yes: nil) }

    /// Over whatever's showing. No `yes` is only an OK.
    private func ask(_ title: String, _ text: String, yes: String?) async -> Bool {
        guard let top = Self.top() else { return false }
        return await withCheckedContinuation { done in
            let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: yes == nil ? "OK" : "Cancel", style: .cancel) { _ in done.resume(returning: false) })
            if let yes {
                let action = UIAlertAction(title: yes, style: .default) { _ in done.resume(returning: true) }
                alert.addAction(action)
                alert.preferredAction = action
            }
            top.present(alert, animated: true)
        }
    }

    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        // Another alert is up: leave it alone.
        return top is UIAlertController ? nil : top
    }
}

extension UIWindow {
    /// A shake goes to whatever has the focus, and up to the window when nothing uses it.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: ShakeToUndo.shaken, object: nil) }
        super.motionEnded(motion, with: event)
    }
}

struct ShakeSection: View {
    @AppStorage(ShakeToUndo.setting) private var on = true

    var body: some View {
        Section {
            Toggle("Shake to undo", isOn: $on)
        } footer: {
            Text("Shake the iPhone to undo the last thing you changed in SirisOS. It says what it is and asks first.")
        }
    }
}
