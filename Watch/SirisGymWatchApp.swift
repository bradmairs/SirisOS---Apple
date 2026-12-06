import Combine
import SwiftUI
import SirisKit

@main
struct SirisGymWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            NavigationStack { WatchRootView() }
                .environmentObject(model)
        }
    }
}

/// The Watch's state: today's plan from the iPhone, the workout in progress, and its rest haptic.
@MainActor
final class WatchModel: ObservableObject {
    @Published var plan: GymPlan?
    @Published var unit = "kg"
    @Published var workout: Workout? { didSet { saveWorkout() } }
    @Published var finished: GymSession?

    let health = WorkoutManager()
    let connector = WatchConnector()
    private var restHaptic: Task<Void, Never>?
    private var healthChanges: AnyCancellable?
    private let defaults = UserDefaults.standard

    init() {
        plan = WatchMessage.decode(GymPlan.self, defaults.data(forKey: WatchMessage.planKey))
        unit = defaults.string(forKey: WatchMessage.unitKey) ?? "kg"
        workout = WatchMessage.decode(Workout.self, defaults.data(forKey: "workout"))
        connector.onContext = { [weak self] plan, unit in
            Task { @MainActor in self?.receive(plan: plan, unit: unit) }
        }
        connector.activate()
        // The heart rate lives on the workout manager: redraw when it changes.
        healthChanges = health.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    func receive(plan: GymPlan?, unit: String?) {
        self.plan = plan
        if let unit { self.unit = unit }
        defaults.set(plan.flatMap { WatchMessage.encode($0) }, forKey: WatchMessage.planKey)
        defaults.set(self.unit, forKey: WatchMessage.unitKey)
    }

    func start() async {
        guard let plan else { return }
        let now = Date()
        finished = nil
        workout = Workout(plan: plan, startedAt: now)
        await health.requestAuthorization()
        try? await health.start(at: now)  // no heart rate is better than no workout
    }

    func logSet(weight: Double?, reps: Int?) {
        workout?.logSet(weight: weight, reps: reps, at: Date())
        scheduleRestHaptic()
    }

    func undo() {
        workout?.undoLastSet()
        restHaptic?.cancel()
    }

    func skipRest() {
        workout?.skipRest()
        restHaptic?.cancel()
    }

    func jump(to index: Int) {
        workout?.jump(to: index)
        restHaptic?.cancel()
    }

    /// End the workout, save it to Health, and hand it to the iPhone to send on to SirisOS.
    func finish() async {
        guard var done = workout else { return }
        restHaptic?.cancel()
        let now = Date()
        done.finish(at: now)
        await health.end(at: now)
        let session = done.session
        if !session.entries.isEmpty { connector.send(session) }
        finished = session
        workout = nil
    }

    func discard() async {
        restHaptic?.cancel()
        await health.end(at: Date(), save: false)
        workout = nil
    }

    private func scheduleRestHaptic() {
        restHaptic?.cancel()
        guard let until = workout?.rest?.until else { return }
        restHaptic = Task { [weak self] in
            let wait = until.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled, let self, self.workout?.rest?.until == until else { return }
            Haptics.restOver()
        }
    }

    private func saveWorkout() {
        defaults.set(workout.flatMap { WatchMessage.encode($0) }, forKey: "workout")
    }
}
