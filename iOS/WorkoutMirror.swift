import Foundation
import HealthKit

/// The Watch's SirisGym workout, mirrored to the iPhone (0.8.0).
///
/// When a workout starts on the Watch, it mirrors its Health workout session here. iOS then starts this app if it
/// isn't running, and keeps it running in the background, even with the iPhone locked, until the workout ends. That
/// keeps the Watch, the iPhone and SirisOS in step while you train: a set ticked on the Watch reaches SirisOS, and one
/// ticked on the phone or the PC reaches the Watch, without unlocking the phone and opening the app. It's also how a
/// workout started on the Watch starts here by itself, with no Shortcut.
@MainActor
final class WorkoutMirror: NSObject {
    static let shared = WorkoutMirror()

    private let store = HKHealthStore()
    private(set) var session: HKWorkoutSession?
    /// A mirrored workout started (the app may have just been launched for it).
    var onStart: (() -> Void)?
    /// It ended.
    var onEnd: (() -> Void)?

    var isMirroring: Bool { session != nil }

    /// At launch, before anything else: iOS hands the mirrored session over through this.
    func listen() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        store.workoutSessionMirroringStartHandler = { mirrored in
            Task { @MainActor in WorkoutMirror.shared.adopt(mirrored) }
        }
    }

    private func adopt(_ mirrored: HKWorkoutSession) {
        session = mirrored
        mirrored.delegate = self
        onStart?()
    }

    private func ended(_ mirrored: HKWorkoutSession) {
        guard mirrored === session else { return }
        session = nil
        onEnd?()
    }
}

extension WorkoutMirror: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in self.ended(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.ended(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in self.ended(workoutSession) }
    }
}
