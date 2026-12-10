import Foundation

/// A countdown to a moment, for `Text(timerInterval:countsDown:)` (0.12.2).
///
/// `Date()...until` traps (a Swift assertion: the range's lower bound is above its upper) as soon as `until` has
/// passed, and a screen can be redrawn a moment after a rest runs out, before it's swapped for the next set. On the Watch
/// that closed SirisGym mid-workout, back to the watch face. This range is never backwards: once `until` has passed
/// it's empty, and the timer shows 0:00.
public enum Countdown {
    public static func range(to until: Date, now: Date = Date()) -> ClosedRange<Date> {
        now...max(now, until)
    }
}
