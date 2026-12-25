import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import SirisKit

@main
struct SirisWidgets: WidgetBundle {
    // 0.25.0: in two halves, as a bundle holds at most ten. The order here is the order in the widget gallery.
    var body: some Widget {
        FirstWidgets().body
        ActionWidgets().body
    }
}

struct ActionWidgets: WidgetBundle {
    var body: some Widget {
        TasksWidget()
        RestedWidget()
        EnergyWidget()
        PlantsWidget()
        BinsWidget()
        QuickActionsWidget()
    }
}

struct FirstWidgets: WidgetBundle {
    var body: some Widget {
        SirisGymLiveActivity()
        WorkTrackerLiveActivity()  // 0.14.0
        TodayWidget()  // 0.18.0: Home Screen and Lock Screen widgets
        GoalsWidget()
        AgendaWidget()  // 0.19.0
        SleepWidget()
        ActivityWidget()
        HabitsWidget()
        GymWidget()
        FuelWidget()  // 0.21.0
    }
}

/// 0.14.0: Work's Now tracker: what's running, counting up, with Pause and Stop.
struct WorkTrackerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkTrackerAttributes.self) { context in
            WorkLockScreen(state: context.state)
                .padding(14)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Work", systemImage: "timer").font(.caption).foregroundStyle(.cyan)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(state.started, style: .timer).monospacedDigit().font(.headline).multilineTextAlignment(.trailing).frame(width: 72)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(state.what).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        if !state.detail.isEmpty { Text(state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkButtons()
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.cyan)
            } compactTrailing: {
                Text(state.started, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 52).foregroundStyle(.cyan)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(.cyan)
            }
        }
    }
}

struct WorkLockScreen: View {
    let state: TrackerActivityState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label("Work", systemImage: "timer").font(.caption).foregroundStyle(.cyan)
                Spacer()
                if let ends = state.focusEnds, ends > Date() {
                    Label { Text(timerInterval: Date()...ends, countsDown: true).monospacedDigit() } icon: { Image(systemName: "scope") }
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.what).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if !state.detail.isEmpty { Text(state.detail).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                }
                Spacer()
                Text(state.started, style: .timer).font(.title2.monospacedDigit().weight(.semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.trailing).frame(width: 96)
            }
            WorkButtons()
        }
    }
}

struct WorkButtons: View {
    var body: some View {
        HStack(spacing: 8) {
            Button(intent: PauseWorkTimerIntent()) { Label("Pause", systemImage: "cup.and.saucer.fill").frame(maxWidth: .infinity) }
                .tint(.cyan)
            Button(intent: StopWorkTimerIntent()) { Label("Stop", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                .tint(.gray)
        }
        .buttonStyle(.bordered)
        .font(.caption.weight(.semibold))
    }
}

/// SirisGym on the Lock Screen and in the Dynamic Island (0.11.0).
struct SirisGymLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SirisGymAttributes.self) { context in
            GymLockScreen(title: context.attributes.title, state: context.state)
                .padding(14)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Set \(state.set)/\(state.sets)", systemImage: "dumbbell.fill").font(.caption).foregroundStyle(.orange)
                }
                // 0.12.3: the rest under the exercise, not in the trailing corner, where the island's curve cut the
                // countdown off ("0:3…").
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(state.exercise).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        IslandRest(state: state)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    GymButtons(state: state)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(.orange)
            } compactTrailing: {
                if let until = restUntil(context) {
                    Text(timerInterval: Countdown.range(to: until), countsDown: true)
                        .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 42).foregroundStyle(.orange)
                } else {
                    Text("\(state.set)/\(state.sets)").monospacedDigit()
                }
            } minimal: {
                // 0.12.5: with another Live Activity going (music, say), iOS shows only this. During a rest it's the
                // countdown, so the rest shows without opening anything; otherwise the dumbbell.
                if let until = restUntil(context) {
                    Text(timerInterval: Countdown.range(to: until), countsDown: true)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .multilineTextAlignment(.center).frame(width: 34)
                        .foregroundStyle(.orange)
                } else {
                    Image(systemName: "dumbbell.fill").foregroundStyle(.orange)
                }
            }
        }
    }
}

/// The rest's end while it's running. The activity goes stale when the rest ends (0.12.5), so this is nil then, without
/// the app having to update it.
private func restUntil(_ context: ActivityViewContext<SirisGymAttributes>) -> Date? {
    guard !context.isStale, let until = context.state.restUntil, until > Date() else { return nil }
    return until
}

struct GymLockScreen: View {
    let title: String
    let state: GymActivityState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: "dumbbell.fill").font(.caption).foregroundStyle(.orange).lineLimit(1)
                Spacer()
                Text("\(state.done)/\(state.total) sets").font(.caption).foregroundStyle(.secondary)
            }
            if state.allDone {
                Text("Every set's done. Finish in SETSTRA.").font(.headline)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.exercise).font(.headline).lineLimit(1)
                        Text("Set \(state.set) of \(state.sets)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    RestTimer(state: state).font(.title3.monospacedDigit().weight(.semibold))
                }
                GymButtons(state: state)
            }
        }
        .foregroundStyle(.white)
    }
}

/// The rest counting down, or nothing.
struct RestTimer: View {
    let state: GymActivityState

    var body: some View {
        if let until = state.restUntil, until > Date() {
            VStack(alignment: .trailing, spacing: 0) {
                Text(timerInterval: Countdown.range(to: until), countsDown: true).multilineTextAlignment(.trailing)
                Text("rest").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// 0.12.3: "Rest 0:31" on one line, for the expanded Dynamic Island. A counting-down `Text` takes all the width it's
/// offered, so it gets a fixed width that fits "10:00" and the line is centred as a whole.
struct IslandRest: View {
    let state: GymActivityState

    var body: some View {
        if let until = state.restUntil, until > Date() {
            HStack(spacing: 4) {
                Text("Rest")
                Text(timerInterval: Countdown.range(to: until), countsDown: true)
                    .monospacedDigit()
                    .frame(width: 42, alignment: .leading)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
            .fixedSize()
        }
    }
}

/// − weight +, and Done for the set shown.
struct GymButtons: View {
    let state: GymActivityState

    var body: some View {
        if !state.allDone {
            HStack(spacing: 8) {
                Button(intent: ChangeGymWeightIntent(up: false)) { Image(systemName: "minus") }
                    .buttonStyle(.bordered).tint(.white)
                Text(state.target).font(.callout.monospacedDigit().weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                Button(intent: ChangeGymWeightIntent(up: true)) { Image(systemName: "plus") }
                    .buttonStyle(.bordered).tint(.white)
                Button(intent: LogGymSetIntent()) { Label("Done", systemImage: "checkmark").labelStyle(.titleAndIcon) }
                    .buttonStyle(.borderedProminent).tint(.orange)
            }
        }
    }
}
