import Foundation

/// The night's HRV (0.9.0), worked out on the iPhone from the readings taken asleep and sent as `hrv_overnight`.
///
/// SirisAI's readiness compares last night's HRV with your usual overnight HRV, because the day's HRV falls with every
/// workout and busy hour. From hourly averages it can only guess where the night starts and ends, so readings from
/// just before bed or just after waking crept in. Here every HRV reading is matched against the sleep itself.
public enum OvernightHRV {
    /// Sleep pieces less than this apart are one night, as SirisAI joins them.
    public static let gap: TimeInterval = 2 * 3600

    /// One reading per night: the mean of the HRV readings taken while asleep (Core, Deep, REM or plain Asleep), dated
    /// at midnight at the start of the day you woke up. When a day has two sleeps (a nap), the longer is the night.
    /// Nights with no readings asleep are left out.
    public static func nights(hrv: [(date: Date, ms: Double)], sleep: [HealthExport.SleepSegment],
                              calendar: Calendar = .current) -> [HealthExport.Reading] {
        let asleep = sleep.filter { [.asleep, .core, .deep, .rem].contains($0.stage) }.sorted { $0.start < $1.start }
        var sessions: [(start: Date, end: Date, pieces: [HealthExport.SleepSegment])] = []
        for piece in asleep {
            if let last = sessions.last, piece.start <= last.end.addingTimeInterval(gap) {
                sessions[sessions.count - 1].end = max(last.end, piece.end)
                sessions[sessions.count - 1].pieces.append(piece)
            } else {
                sessions.append((piece.start, piece.end, [piece]))
            }
        }
        var byDay: [Date: (length: TimeInterval, pieces: [HealthExport.SleepSegment])] = [:]
        for s in sessions {
            let day = calendar.startOfDay(for: s.end)
            let length = s.end.timeIntervalSince(s.start)
            if let kept = byDay[day], kept.length >= length { continue }
            byDay[day] = (length, s.pieces)
        }
        return byDay.keys.sorted().compactMap { day in
            let pieces = byDay[day]!.pieces
            let taken = hrv.filter { r in pieces.contains { $0.start <= r.date && r.date <= $0.end } }.map(\.ms)
            guard !taken.isEmpty else { return nil }
            return .qty(day, taken.reduce(0, +) / Double(taken.count))
        }
    }
}
