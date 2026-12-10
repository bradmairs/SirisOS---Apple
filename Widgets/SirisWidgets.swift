import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import SirisKit

@main
struct SirisWidgets: WidgetBundle {
    var body: some Widget {
        SirisGymLiveActivity()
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
                DynamicIslandExpandedRegion(.trailing) {
                    RestTimer(state: state).font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.exercise).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    GymButtons(state: state)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(.orange)
            } compactTrailing: {
                if let until = state.restUntil, until > Date() {
                    Text(timerInterval: Countdown.range(to: until), countsDown: true).monospacedDigit().frame(maxWidth: 44)
                } else {
                    Text("\(state.set)/\(state.sets)").monospacedDigit()
                }
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(.orange)
            }
        }
    }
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
                Text("Every set's done. Finish in SirisGym.").font(.headline)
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
