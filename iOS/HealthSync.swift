import Foundation
import HealthKit
import UIKit
import SirisKit

/// Apple Health and Fitness to SirisOS (0.3.0, SirisOS 12.24), in place of Health Auto Export.
///
/// - What it reads: activity and the rings (steps, move, exercise, stand), heart rate, resting heart rate, HRV,
///   breathing, blood oxygen, wrist temperature, sleep stages, mindful minutes, body measurements, water, caffeine,
///   food energy and protein, and workouts with their heart rate. From 0.15.0 also alcoholic drinks, and on iOS 18
///   breathing disturbances in sleep and State of Mind, for "what's costing your sleep" (SirisAI 4.49).
///   From 0.22.0 toothbrushing, for the year's electric toothbrush goal.
///   It only reads; it never writes to Health.
/// - When: on opening the app, and in the background when Health has something new (no more than every 15 minutes).
/// - What it sends: whole days an hour at a time (`HealthSyncWindow`), so a day sent again replaces itself.
@MainActor
final class HealthSync: ObservableObject {
    static let shared = HealthSync()

    @Published private(set) var connected: Bool
    @Published private(set) var lastSynced: Date?
    @Published private(set) var lastResult: String?
    @Published private(set) var syncing = false

    private let store = HKHealthStore()
    private let api = APIClient(store: KeychainCredentialStore())
    private let defaults = UserDefaults.standard
    private var observing = false

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private init() {
        connected = defaults.bool(forKey: "health.connected")
        lastSynced = defaults.object(forKey: "health.lastSynced") as? Date
        lastResult = defaults.string(forKey: "health.lastResult")
    }

    // MARK: What it reads

    enum How { case sum, mean, last, range }

    struct Quantity {
        let id: HKQuantityTypeIdentifier
        let name: String  // Health Auto Export's name, which SirisAI reads
        let unit: HKUnit
        let units: String
        let how: How
    }

    /// Everything read by the hour: `base`, plus what only iOS 18 has.
    static var quantities: [Quantity] {
        var all = base
        if #available(iOS 18.0, *) {
            all.append(.init(id: .appleSleepingBreathingDisturbances, name: "sleeping_breathing_disturbances", unit: .count(), units: "count", how: .mean))
        }
        return all
    }

    private static let base: [Quantity] = [
        // Activity, and the Fitness rings: Move (active energy), Exercise, and Stand (below)
        .init(id: .stepCount, name: "step_count", unit: .count(), units: "count", how: .sum),
        .init(id: .activeEnergyBurned, name: "active_energy", unit: .kilocalorie(), units: "kcal", how: .sum),
        .init(id: .basalEnergyBurned, name: "basal_energy_burned", unit: .kilocalorie(), units: "kcal", how: .sum),
        .init(id: .appleExerciseTime, name: "apple_exercise_time", unit: .minute(), units: "min", how: .sum),
        .init(id: .distanceWalkingRunning, name: "walking_running_distance", unit: .meterUnit(with: .kilo), units: "km", how: .sum),
        .init(id: .flightsClimbed, name: "flights_climbed", unit: .count(), units: "count", how: .sum),
        .init(id: .timeInDaylight, name: "time_in_daylight", unit: .minute(), units: "min", how: .sum),
        // Heart and breathing
        .init(id: .heartRate, name: "heart_rate", unit: .count().unitDivided(by: .minute()), units: "count/min", how: .range),
        .init(id: .restingHeartRate, name: "resting_heart_rate", unit: .count().unitDivided(by: .minute()), units: "count/min", how: .mean),
        .init(id: .heartRateVariabilitySDNN, name: "heart_rate_variability_sdnn", unit: .secondUnit(with: .milli), units: "ms", how: .mean),
        .init(id: .walkingHeartRateAverage, name: "walking_heart_rate_average", unit: .count().unitDivided(by: .minute()), units: "count/min", how: .mean),
        .init(id: .respiratoryRate, name: "respiratory_rate", unit: .count().unitDivided(by: .minute()), units: "count/min", how: .mean),
        .init(id: .oxygenSaturation, name: "oxygen_saturation", unit: .percent(), units: "%", how: .mean),
        .init(id: .appleSleepingWristTemperature, name: "apple_sleeping_wrist_temperature", unit: .degreeCelsius(), units: "degC", how: .mean),
        .init(id: .vo2Max, name: "vo2_max", unit: HKUnit(from: "ml/kg*min"), units: "ml/(kg·min)", how: .last),
        // Body
        .init(id: .bodyMass, name: "body_mass", unit: .gramUnit(with: .kilo), units: "kg", how: .last),
        .init(id: .bodyFatPercentage, name: "body_fat_percentage", unit: .percent(), units: "%", how: .last),
        .init(id: .bodyMassIndex, name: "body_mass_index", unit: .count(), units: "count", how: .last),
        .init(id: .leanBodyMass, name: "lean_body_mass", unit: .gramUnit(with: .kilo), units: "kg", how: .last),
        // Food and drink
        .init(id: .dietaryWater, name: "dietary_water", unit: .literUnit(with: .milli), units: "mL", how: .sum),
        .init(id: .dietaryCaffeine, name: "dietary_caffeine", unit: .gramUnit(with: .milli), units: "mg", how: .sum),
        .init(id: .dietaryEnergyConsumed, name: "dietary_energy", unit: .kilocalorie(), units: "kcal", how: .sum),
        .init(id: .dietaryProtein, name: "protein", unit: .gram(), units: "g", how: .sum),
        .init(id: .numberOfAlcoholicBeverages, name: "number_of_alcoholic_beverages", unit: .count(), units: "count", how: .sum),
    ]

    private static var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = Set(quantities.map { HKQuantityType($0.id) })
        types.insert(HKCategoryType(.sleepAnalysis))
        types.insert(HKCategoryType(.appleStandHour))
        types.insert(HKCategoryType(.mindfulSession))
        types.insert(HKCategoryType(.toothbrushingEvent))
        types.insert(HKObjectType.workoutType())
        types.insert(HKObjectType.activitySummaryType())
        if #available(iOS 18.0, *) { types.insert(HKObjectType.stateOfMindType()) }
        return types
    }

    /// What wakes the app in the background: a new day's activity, a night's sleep, a workout, the morning's HRV,
    /// a brush of the teeth (0.22.0), so the night's is in before morning.
    private static var watched: [HKSampleType] {
        [HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKCategoryType(.sleepAnalysis),
         HKObjectType.workoutType(), HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate),
         HKQuantityType(.bodyMass), HKCategoryType(.toothbrushingEvent)]
    }

    // MARK: Connecting

    /// Ask to read Health (iOS shows its sheet once; after that it's Settings → Health → Data Access), then sync.
    func connect() async {
        guard Self.available else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.readTypes)
            connected = true
            defaults.set(true, forKey: "health.connected")
            startObserving()
            await sync(force: true)
        } catch {
            lastResult = "Couldn't ask for Health: \(error.localizedDescription)"
        }
    }

    /// 0.15.0: once connected, ask again only for types added since (alcoholic drinks, breathing disturbances, State
    /// of Mind). iOS shows its sheet just for those, once; when nothing is new it doesn't ask. In the foreground only.
    func askForNewTypes() async {
        guard connected, Self.available else { return }
        guard let status = try? await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes),
              status == .shouldRequest else { return }
        try? await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    func disconnect() {
        connected = false
        defaults.set(false, forKey: "health.connected")
        store.disableAllBackgroundDelivery { _, _ in }
    }

    /// At launch (also a background launch by HealthKit): keep listening for new data.
    func startObserving() {
        guard connected, !observing, Self.available else { return }
        observing = true
        for type in Self.watched {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, done, error in
                guard error == nil else { done(); return }
                Task { @MainActor in
                    await HealthSync.shared.syncInBackground()
                    await Notifier.shared.collect()  // 0.4.0: a Health wake-up also brings in SirisOS's notifications
                    await RemindersSync.shared.sync()  // 0.28.0: last, so it never holds up the others
                    done()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
        }
    }

    // MARK: Syncing

    /// Opening the app syncs if the last one was more than 10 minutes ago.
    func syncIfDue() async {
        guard connected else { return }
        if let lastSynced, Date().timeIntervalSince(lastSynced) < 10 * 60 { return }
        await sync()
    }

    private func syncInBackground() async {
        if let lastSynced, Date().timeIntervalSince(lastSynced) < 15 * 60 { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Health to SirisOS")
        await sync()
        await WristSync.shared.push()  // 0.31.0: readiness, battery and strain may have moved
        UIApplication.shared.endBackgroundTask(task)
    }

    func sync(force: Bool = false) async {
        guard connected, !syncing, Self.available, await api.isPaired else { return }
        syncing = true
        defer { syncing = false }
        let now = Date()
        let window = HealthSyncWindow.range(lastSynced: lastSynced, now: now)
        do {
            let export = try await read(window)
            if export.isEmpty && !force { return }
            let result = try await api.importHealth(export)
            lastSynced = now
            lastResult = "Sent \(export.count) readings: SirisOS saved \(result.summary)."
            defaults.set(now, forKey: "health.lastSynced")
            if HealthBackfill.serverIsReady(result) { try? await backfill(now: now) }  // a failed month is tried again next sync
        } catch is CancellationError {
            return
        } catch HKError.errorDatabaseInaccessible {
            // The phone is locked: Health can't be read until it's unlocked.
        } catch {
            lastResult = "Didn't send: \(error.localizedDescription)"
        }
        defaults.set(lastResult, forKey: "health.lastResult")
    }

    /// The last 120 days sent again, once for each `HealthBackfill.round`, a month each sync, so SirisAI works out past
    /// nights by its newest rules (0.19.1: sleep and readiness; 0.24.0: wake-ups, once the server keeps them).
    /// Then every older night, once (0.26.0).
    private func backfill(now: Date) async throws {
        let key = "health.backfill.\(HealthBackfill.round)"
        let from = defaults.object(forKey: key) as? Date
        if defaults.bool(forKey: key + ".done") { return try await oldNights(now: now) }
        guard let window = HealthBackfill.next(sentFrom: from, now: now, calendar: calendar) else {
            defaults.set(true, forKey: key + ".done")
            return
        }
        let export = try await read(window)
        if !export.isEmpty { _ = try await api.importHealth(export) }
        defaults.set(window.start, forKey: key)
    }

    /// 0.26.0: the nights before those, a few months each sync, back to the first night Apple Health has.
    private func oldNights(now: Date) async throws {
        let key = "health.oldNights"
        if defaults.bool(forKey: key + ".done") { return }
        guard let first = try await firstNight() else { return }  // none yet, or not allowed to read it
        for _ in 0..<OldNights.perSync {
            guard let window = OldNights.next(sentFrom: defaults.object(forKey: key) as? Date, firstNight: first, now: now, calendar: calendar) else {
                defaults.set(true, forKey: key + ".done")
                return
            }
            let export = try await readNights(window)
            if !export.isEmpty { _ = try await api.importHealth(export) }
            defaults.set(window.start, forKey: key)
        }
    }

    // MARK: Reading

    /// When the oldest sleep in Apple Health ended.
    private func firstNight() async throws -> Date? {
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis))],
                                            sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
        return try await query.result(for: store).first?.endDate
    }

    /// The nights in a window and what bears on them, without workouts or the rest of the day (`OldNights`).
    private func readNights(_ window: DateInterval) async throws -> HealthExport {
        var export = HealthExport()
        export.sleep = try await sleep(in: window)
        guard !export.sleep.isEmpty else { return export }  // the Watch wasn't worn to bed that month
        for quantity in Self.quantities where OldNights.metrics.contains(quantity.name) {
            export.metrics.append(.init(name: quantity.name, units: quantity.units, readings: try await hourly(quantity, in: window)))
        }
        export.metrics.append(try await overnightHRV(in: window, sleep: export.sleep))
        return export
    }

    private func overnightHRV(in window: DateInterval, sleep: [HealthExport.SleepSegment]) async throws -> HealthExport.Metric {
        let firstDay = calendar.startOfDay(for: window.start)
        let nights = OvernightHRV.nights(hrv: try await hrvReadings(in: window), sleep: sleep, calendar: calendar)
            .filter { $0.date >= firstDay }
        return .init(name: "hrv_overnight", units: "ms", readings: nights)
    }

    private func read(_ window: DateInterval) async throws -> HealthExport {
        var export = HealthExport()
        for quantity in Self.quantities {
            let readings = try await hourly(quantity, in: window)
            export.metrics.append(.init(name: quantity.name, units: quantity.units, readings: readings))
        }
        export.metrics.append(.init(name: "apple_stand_hour", units: "count", readings: try await standHours(in: window)))
        export.metrics.append(.init(name: "mindful_minutes", units: "min", readings: try await minutesByHour(.mindfulSession, in: window)))
        export.metrics.append(.init(name: "toothbrushing", units: "min", readings: try await minutesByHour(.toothbrushingEvent, in: window)))
        export.sleep = try await sleep(in: window)
        // 0.9.0: the night's HRV from the readings taken asleep, for SirisAI's readiness (SirisAI 4.44).
        export.metrics.append(try await overnightHRV(in: window, sleep: export.sleep))
        export.workouts = try await workouts(in: window)
        if #available(iOS 18.0, *) { export.moods = (try? await moods(in: window)) ?? [] }
        return export
    }

    private var calendar: Calendar { .current }

    private func hourly(_ quantity: Quantity, in window: DateInterval) async throws -> [HealthExport.Reading] {
        let type = HKQuantityType(quantity.id)
        let options: HKStatisticsOptions
        switch quantity.how {
        case .sum: options = .cumulativeSum
        case .mean: options = .discreteAverage
        case .last: options = .mostRecent
        case .range: options = [.discreteAverage, .discreteMin, .discreteMax]
        }
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate), options: options,
            anchorDate: calendar.startOfDay(for: window.start), intervalComponents: DateComponents(hour: 1))
        let collection: HKStatisticsCollection
        do {
            collection = try await query.result(for: store)
        } catch let error as HKError where error.code == .errorNoData || error.code == .errorAuthorizationNotDetermined {
            return []
        }
        var readings: [HealthExport.Reading] = []
        collection.enumerateStatistics(from: window.start, to: window.end) { stats, _ in
            let unit = quantity.unit
            switch quantity.how {
            case .sum:
                if let v = stats.sumQuantity()?.doubleValue(for: unit), v > 0 { readings.append(.qty(stats.startDate, v)) }
            case .mean:
                if let v = stats.averageQuantity()?.doubleValue(for: unit) { readings.append(.qty(stats.startDate, v)) }
            case .last:
                if let v = stats.mostRecentQuantity()?.doubleValue(for: unit) { readings.append(.qty(stats.startDate, v)) }
            case .range:
                if let avg = stats.averageQuantity()?.doubleValue(for: unit), let lo = stats.minimumQuantity()?.doubleValue(for: unit),
                   let hi = stats.maximumQuantity()?.doubleValue(for: unit) {
                    readings.append(.range(stats.startDate, avg: avg, min: lo, max: hi))
                }
            }
        }
        return readings
    }

    private func categorySamples(_ id: HKCategoryTypeIdentifier, in window: DateInterval) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(id), predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store)
    }

    /// State of Mind (0.15.0): each entry logged in the Health app or on the Watch, with its valence.
    @available(iOS 18.0, *)
    private func moods(in window: DateInterval) async throws -> [HealthExport.Mood] {
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end)
        let query = HKSampleQueryDescriptor(predicates: [.stateOfMind(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store).map { HealthExport.Mood(start: $0.startDate, valence: $0.valence) }
    }

    /// The Stand ring: 1 for each hour stood, dated on that hour.
    private func standHours(in window: DateInterval) async throws -> [HealthExport.Reading] {
        let stood = try await categorySamples(.appleStandHour, in: window)
            .filter { $0.value == HKCategoryValueAppleStandHour.stood.rawValue }
        let hours = Set(stood.compactMap { calendar.dateInterval(of: .hour, for: $0.startDate)?.start })
        return hours.sorted().map { .qty($0, 1) }
    }

    /// Minutes of something with a start and an end, added up for each hour it started in: mindful minutes (Mindfulness
    /// on the Watch, breathing apps), and toothbrushing (an electric toothbrush's app).
    private func minutesByHour(_ id: HKCategoryTypeIdentifier, in window: DateInterval) async throws -> [HealthExport.Reading] {
        HealthExport.minutesByHour(try await categorySamples(id, in: window).map { ($0.startDate, $0.endDate) }, calendar: calendar)
    }

    /// Every HRV reading, with its time, from the same wider window as sleep (a night starts the evening before).
    private func hrvReadings(in window: DateInterval) async throws -> [(date: Date, ms: Double)] {
        let wider = DateInterval(start: window.start.addingTimeInterval(-12 * 3600), end: window.end)
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRateVariabilitySDNN),
                                         predicate: HKQuery.predicateForSamples(withStart: wider.start, end: wider.end))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let ms = HKUnit.secondUnit(with: .milli)
        do {
            return try await query.result(for: store).map { ($0.startDate, $0.quantity.doubleValue(for: ms)) }
        } catch let error as HKError where error.code == .errorNoData || error.code == .errorAuthorizationNotDetermined {
            return []
        }
    }

    /// Sleep by stage, from every source (the Watch, the iPhone, a bed sensor). 0.19.1: SirisAI counts the time asleep
    /// as the union of them all, as My SETSTRA does (SirisAI 4.52), so overlaps aren't counted twice; keeping only the
    /// staged sources lost a night the Watch half-missed.
    private func sleep(in window: DateInterval) async throws -> [HealthExport.SleepSegment] {
        let wider = DateInterval(start: window.start.addingTimeInterval(-12 * 3600), end: window.end.addingTimeInterval(12 * 3600))
        let segments: [HealthExport.SleepSegment] = try await categorySamples(.sleepAnalysis, in: wider).compactMap { s in
            HealthExport.SleepStage(rawValue: s.value).map { .init(start: s.startDate, end: s.endDate, stage: $0) }
        }
        let past = window.end <= calendar.startOfDay(for: Date())
        return HealthExport.nights(segments, from: window.start, until: past ? window.end : nil)
    }

    private func workouts(in window: DateInterval) async throws -> [HealthExport.Workout] {
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end)
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        var out: [HealthExport.Workout] = []
        for w in try await query.result(for: store) {
            let distance = [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming]
                .compactMap { w.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)) }
                .first
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            out.append(.init(id: w.uuid.uuidString, name: Self.name(of: w), start: w.startDate, end: w.endDate,
                             km: distance, kcal: kcal, heartRate: try await beats(from: w.startDate, to: w.endDate)))
        }
        return out
    }

    /// Heart rate a minute at a time through a workout (SirisGym lines each set up with it).
    private func beats(from start: Date, to end: Date) async throws -> [HealthExport.Workout.Beat] {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: [.discreteAverage, .discreteMax], anchorDate: start, intervalComponents: DateComponents(minute: 1))
        guard let collection = try? await query.result(for: store) else { return [] }
        var beats: [HealthExport.Workout.Beat] = []
        collection.enumerateStatistics(from: start, to: end) { stats, _ in
            if let avg = stats.averageQuantity()?.doubleValue(for: bpm), let top = stats.maximumQuantity()?.doubleValue(for: bpm) {
                beats.append(.init(date: stats.startDate, avg: avg, max: top))
            }
        }
        return beats
    }

    /// The name Health Auto Export would give it: SirisAI counts a name with "run" in it towards running km, and
    /// SirisTrail keeps the walks and hikes.
    static func name(of workout: HKWorkout) -> String {
        let indoor = workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool
        let place = indoor == true ? "Indoor " : indoor == false ? "Outdoor " : ""
        switch workout.workoutActivityType {
        case .running: return place + "Run"
        case .walking: return place + "Walk"
        case .cycling: return place + "Cycle"
        case .hiking: return "Hiking"
        case .swimming: return indoor == false ? "Open Water Swim" : "Pool Swim"
        case .traditionalStrengthTraining: return "Traditional Strength Training"
        case .functionalStrengthTraining: return "Functional Strength Training"
        case .highIntensityIntervalTraining: return "High Intensity Interval Training"
        case .coreTraining: return "Core Training"
        case .yoga: return "Yoga"
        case .pilates: return "Pilates"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rower"
        case .stairClimbing, .stairs: return "Stair Stepper"
        case .mixedCardio: return "Mixed Cardio"
        case .cooldown: return "Cooldown"
        case .flexibility: return "Flexibility"
        case .mindAndBody: return "Mind and Body"
        case .cardioDance, .socialDance: return "Dance"
        case .kickboxing: return "Kickboxing"
        case .boxing: return "Boxing"
        case .tennis: return "Tennis"
        case .golf: return "Golf"
        case .soccer: return "Soccer"
        case .basketball: return "Basketball"
        case .crossTraining: return "Cross Training"
        case .surfingSports: return "Surfing"
        case .paddleSports: return "Paddling"
        default: return "Other"
        }
    }
}
