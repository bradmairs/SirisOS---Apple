import Foundation

/// A workout as it happens on the Watch, mirrored on the iPhone (0.4.0), like Jefit's live session.
///
/// The Watch sends `WatchMessage.live(…)` whenever the workout changes (a set ticked, a rest, another exercise) and
/// its heart rate every few seconds, with `sendMessage` while the iPhone is reachable. The iPhone folds them into a
/// `LiveWorkoutFeed` and draws it. The finished workout still goes the old, queued way (`transferUserInfo`), so a
/// live link that drops never loses a workout.
public struct LiveWorkoutFeed: Equatable, Sendable {
    public struct Beat: Equatable, Sendable, Codable {
        public let at: Date
        public let bpm: Double
    }

    public private(set) var workout: Workout?
    public private(set) var heartRate: Double = 0
    public private(set) var beats: [Beat] = []
    /// When the Watch was last heard from: after `quietAfter` the screen says it's out of reach.
    public private(set) var heardAt: Date?
    /// The last workout that ended while being watched, for the summary.
    public private(set) var ended: Workout?

    public static let quietAfter: TimeInterval = 45

    public init() {}

    public var isLive: Bool { workout != nil }

    public func isQuiet(now: Date) -> Bool {
        guard let heardAt else { return true }
        return now.timeIntervalSince(heardAt) > Self.quietAfter
    }

    public var averageHeartRate: Double? { beats.isEmpty ? nil : beats.map(\.bpm).reduce(0, +) / Double(beats.count) }
    public var maxHeartRate: Double? { beats.map(\.bpm).max() }

    /// Fold in a message from the Watch. Returns false if it wasn't a live message.
    @discardableResult
    public mutating func receive(_ message: [String: Any], now: Date = Date()) -> Bool {
        var handled = false
        if let data = message[WatchMessage.liveKey], let w = WatchMessage.decode(Workout.self, data) {
            if workout?.id != w.id {  // a new workout: start the line again
                beats = []
                ended = nil
            }
            workout = w
            handled = true
        }
        if let bpm = message[WatchMessage.heartRateKey] as? Double, bpm > 0 {
            let id = message[WatchMessage.liveIDKey] as? String
            if id == nil || id == workout?.id {
                heartRate = bpm
                let at = (message[WatchMessage.atKey] as? Double).map(Date.init(timeIntervalSince1970:)) ?? now
                if beats.last.map({ at > $0.at }) ?? true { beats.append(Beat(at: at, bpm: bpm)) }
                if beats.count > 3_600 { beats.removeFirst(beats.count - 3_600) }
            }
            handled = true
        }
        if let id = message[WatchMessage.liveEndedKey] as? String {
            if workout?.id == id {
                ended = workout
                workout = nil
                heartRate = 0
            }
            handled = true
        }
        if handled { heardAt = now }
        return handled
    }

    /// Forget the summary once it's been seen.
    public mutating func dismissEnded() { ended = nil }
}

extension WatchMessage {
    public static let liveKey = "liveWorkout"
    public static let liveIDKey = "liveID"
    public static let liveEndedKey = "liveEnded"
    public static let heartRateKey = "hr"
    public static let atKey = "at"

    /// The workout as it stands, with the heart rate.
    public static func live(_ workout: Workout, heartRate: Double, at: Date) -> [String: Any] {
        var message: [String: Any] = [liveIDKey: workout.id, atKey: at.timeIntervalSince1970]
        if let data = encode(workout) { message[liveKey] = data }
        if heartRate > 0 { message[heartRateKey] = heartRate }
        return message
    }

    /// Just the heart rate, between changes.
    public static func beat(_ bpm: Double, workoutID: String, at: Date) -> [String: Any] {
        [heartRateKey: bpm, liveIDKey: workoutID, atKey: at.timeIntervalSince1970]
    }

    public static func ended(_ workoutID: String) -> [String: Any] { [liveEndedKey: workoutID] }
}

extension Workout {
    /// Sets done in the whole workout, and planned.
    public var setsLogged: Int { entries.reduce(0) { $0 + $1.sets.count } }
    public var setsPlanned: Int { exercises.reduce(0) { $0 + $1.sets } }
    /// Weight × reps added up, for the volume line.
    public var volume: Double {
        entries.flatMap(\.sets).reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) }
    }
}
