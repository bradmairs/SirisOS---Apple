import LocalAuthentication
import SwiftUI
import SirisKit

/// Lock SirisOS with Face ID (0.4.0): your finances, health and home are in it. Asks when the app opens and when it
/// comes back after five minutes away; off until you turn it on in Settings.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "lock.enabled") } }
    @Published private(set) var locked: Bool
    private var leftAt: Date?

    private init() {
        let on = UserDefaults.standard.bool(forKey: "lock.enabled")
        enabled = on
        locked = on
    }

    static var biometry: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "your passcode"
        }
    }

    func wentAway() { leftAt = Date() }

    func cameBack() {
        guard enabled else { return }
        if let leftAt, Date().timeIntervalSince(leftAt) > 5 * 60 { locked = true }
        if locked { Task { await unlock() } }
    }

    func unlock() async {
        let context = LAContext()
        do {
            if try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock SirisOS") {
                locked = false
                leftAt = nil
            }
        } catch {
            // Cancelled: stay locked, with the button to try again.
        }
    }

    /// Turning it on checks it works first.
    func turnOn() async {
        let context = LAContext()
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Lock SirisOS with \(Self.biometry)")) == true {
            enabled = true
        }
    }
}

struct LockScreen: View {
    @ObservedObject var lock = AppLock.shared

    var body: some View {
        ZStack {
            Siris.wallpaper
            VStack(spacing: 18) {
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Siris.accent)
                Text("SirisOS is locked").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(Siris.ink)
                Button("Unlock with \(AppLock.biometry)") { Task { await lock.unlock() } }
                    .buttonStyle(SirisButtonStyle())
                    .frame(maxWidth: 260)
            }
        }
    }
}
