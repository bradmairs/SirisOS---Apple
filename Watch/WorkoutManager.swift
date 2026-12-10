import Foundation
import HealthKit

/// The HealthKit side of a workout: a strength training session that keeps the app running,
/// reads live heart rate, and is saved to Health (and the Fitness rings) when it ends.
/// SirisAI already reads Health, so the heart rate lines up with each set as it does today.
@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    @Published var heartRate: Double = 0
    /// Active calories so far (0.5.0). These are Apple's: the Watch works them out for a Traditional Strength
    /// Training workout from your heart rate, movement and Health details, exactly as its own Workout app does.
    @Published var energy: Double = 0
    /// Total calories so far (0.9.0): active plus resting, both from the same Traditional Strength Training workout,
    /// as the Workout app's Total Calories.
    @Published var totalEnergy: Double = 0

    var isRunning: Bool { session != nil }
    /// 0.6.0: the Health workout is actually running. That's what keeps SirisGym on the screen when you lower your
    /// wrist, instead of going back to the watch face. False means it failed or stopped: the Watch starts it again.
    @Published private(set) var isLive = false
    /// The workout just saved to Health, for its effort rating (0.7.0).
    @Published private(set) var lastWorkout: HKWorkout?
    /// Called when the Health workout stops by itself (an error, or watchOS ended it) while a workout is going.
    var onStopped: (() -> Void)?

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        var share: Set<HKSampleType> = [HKObjectType.workoutType()]
        if #available(watchOS 11.0, *) { share.insert(HKQuantityType(.workoutEffortScore)) }  // 0.7.0: the effort rating
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKQuantityType(.basalEnergyBurned),
                                       HKObjectType.workoutType()]
        try? await store.requestAuthorization(toShare: share, read: read)
    }

    /// The workout Apple Fitness shows: Traditional Strength Training, indoors. The live data source is the Watch's
    /// own, so heart rate and calories are collected, and counted towards the rings, the way Apple's Workout app does.
    static var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }

    func start(at date: Date) async throws {
        guard session == nil else { return }  // already going (started from the iPhone, or recovered)
        let configuration = Self.configuration
        let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        builder.delegate = self
        session.delegate = self
        self.session = session
        self.builder = builder
        energy = 0
        totalEnergy = 0
        lastWorkout = nil
        session.startActivity(with: date)
        isLive = true
        try await builder.beginCollection(at: date)
        mirror(session)
    }

    /// The Watch app was closed (or crashed) mid-workout: pick the same Health workout up again, so it stays one
    /// workout in Fitness with all its calories.
    func recover() async {
        guard session == nil, let session = try? await store.recoverActiveWorkoutSession() else { return }
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
        builder.delegate = self
        session.delegate = self
        self.session = session
        self.builder = builder
        isLive = session.state == .running || session.state == .paused
        read(builder)
        mirror(session)
    }

    func end(at date: Date, save: Bool = true) async {
        guard let session, let builder else { return }
        // Forget it first, so its "ended" news isn't taken for the workout stopping by itself (0.6.0).
        self.session = nil
        self.builder = nil
        isLive = false
        session.end()
        try? await builder.endCollection(at: date)
        if save {
            try? await builder.addMetadata([HKMetadataKeyIndoorWorkout: true, HKMetadataKeyWorkoutBrandName: "SirisGym"])
            lastWorkout = try? await builder.finishWorkout()
        } else {
            builder.discardWorkout()
        }
        self.session = nil
        self.builder = nil
        isLive = false
        heartRate = 0
        energy = 0
        totalEnergy = 0
    }

    /// The saved workout's active and total calories (0.9.0), for the finished screen.
    var lastCalories: (active: Double, total: Double)? {
        guard let w = lastWorkout,
              let active = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        else { return nil }
        let basal = w.statistics(for: HKQuantityType(.basalEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
        return (active, active + basal)
    }

    /// 0.7.0: rate the effort, 1 (easy) to 10 (all out), as Apple's Workout app asks at the end. It goes on the workout
    /// in Health and Fitness (watchOS 11 and later). False when it couldn't be saved.
    func rateEffort(_ score: Int) async -> Bool {
        guard let workout = lastWorkout else { return false }
        guard #available(watchOS 11.0, *) else { return false }
        let type = HKQuantityType(.workoutEffortScore)
        let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(min(max(score, 1), 10))),
                                      start: workout.startDate, end: workout.endDate)
        do {
            try await store.relateWorkoutEffortSample(sample, with: workout, activity: nil)
            return true
        } catch {
            return false
        }
    }

    func forgetLastWorkout() { lastWorkout = nil }

    /// 0.8.0: mirror the workout to the iPhone, which keeps the SirisOS app there running (even locked) until it ends,
    /// so the two stay in step, and a workout started here starts there too.
    private func mirror(_ session: HKWorkoutSession) {
        Task { try? await session.startMirroringToCompanionDevice() }
    }

    /// The Health workout stopped by itself: forget it, so the next start makes a new one.
    private func lost(_ stopped: HKWorkoutSession) {
        guard stopped === session else { return }
        session = nil
        builder = nil
        isLive = false
        onStopped?()
    }

    private func read(_ builder: HKLiveWorkoutBuilder) {
        if let quantity = builder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity() {
            heartRate = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        }
        if let quantity = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity() {
            energy = quantity.doubleValue(for: .kilocalorie())
        }
        totalEnergy = energy + (builder.statistics(for: HKQuantityType(.basalEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0)
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        var bpm: Double?
        var kcal: Double?
        var basal: Double?
        if collectedTypes.contains(HKQuantityType(.heartRate)) {
            bpm = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        }
        if collectedTypes.contains(HKQuantityType(.activeEnergyBurned)) {
            kcal = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        }
        if collectedTypes.contains(HKQuantityType(.basalEnergyBurned)) {
            basal = workoutBuilder.statistics(for: HKQuantityType(.basalEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        }
        Task { @MainActor in
            if let bpm { self.heartRate = bpm }
            if let kcal { self.energy = kcal }
            if kcal != nil || basal != nil {
                let resting = basal ?? (self.totalEnergy - self.energy)
                self.totalEnergy = self.energy + max(0, resting)
            }
        }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard workoutSession === self.session else { return }
            switch toState {
            case .running, .paused: self.isLive = true
            case .stopped, .ended: self.lost(workoutSession)
            default: break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.lost(workoutSession) }
    }
}
