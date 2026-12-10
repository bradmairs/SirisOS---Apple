import Charts
import SwiftUI
import SirisKit

/// The workout running on the Watch, live on the iPhone (0.4.0), like Jefit's session screen: the time, heart rate
/// with its line, the rest counting down, the set you're on and every set ticked so far.
struct LiveWorkoutView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Siris.wallpaper
                ScrollView {
                    VStack(spacing: 14) {
                        if let workout = model.live.workout {
                            LiveContent(feed: model.live, workout: workout, unit: model.gymUnit)
                        } else if let ended = model.live.ended {
                            EndedCard(feed: model.live, workout: ended, unit: model.gymUnit, close: {
                                model.live.dismissEnded()
                                dismiss()
                            }, openInGym: {
                                model.live.dismissEnded()
                                dismiss()
                                model.web.open(path: "/gym?view=history")
                            })
                        } else {
                            ContentUnavailableView("No workout on the Watch", systemImage: "applewatch",
                                                   description: Text("Start one in SirisGym on your Watch and it shows here live."))
                        }
                    }
                    .padding(16)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Minimise")
                }
                ToolbarItem(placement: .principal) {
                    Label("SirisGym live", systemImage: "applewatch.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .tint(Siris.accent)
        .environment(\.colorScheme, .dark)
    }
}

private struct LiveContent: View {
    let feed: LiveWorkoutFeed
    let workout: Workout
    let unit: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            if feed.isQuiet(now: context.date) {
                Label("Waiting for the Watch… Keep SirisGym open on it, and the iPhone nearby.", systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(.footnote)
                    .foregroundStyle(Siris.warning)
                    .glassCard(radius: 18, padding: 12)
            }
        }
        HeaderCard(workout: workout, unit: unit)
        HeartCard(feed: feed)
        if let rest = workout.rest, rest.until > Date() {
            RestCard(rest: rest)
        }
        if let ex = workout.current {
            CurrentCard(workout: workout, exercise: ex, unit: unit)
        }
        ExercisesCard(workout: workout, unit: unit)
    }
}

private struct HeaderCard: View {
    let workout: Workout
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(workout.plan?.title ?? "Workout")
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(Siris.ink)
            HStack(spacing: 0) {
                Stat(title: "Time") {
                    Text(workout.startedAt, style: .timer).monospacedDigit()
                }
                Stat(title: "Sets") {
                    Text("\(workout.setsLogged)/\(workout.setsPlanned)").monospacedDigit()
                }
                Stat(title: "Volume") {
                    Text("\(Int(workout.volume)) \(unit)").monospacedDigit()
                }
            }
            ProgressView(value: Double(workout.setsLogged), total: Double(max(1, workout.setsPlanned)))
                .tint(Siris.mint)
        }
        .glassCard()
    }
}

private struct Stat<Value: View>: View {
    let title: String
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink3)
            value().font(.system(.title3, design: .rounded).weight(.semibold)).foregroundStyle(Siris.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HeartCard: View {
    let feed: LiveWorkoutFeed

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(Siris.zone(feed.heartRate))
                    .symbolEffect(.pulse, options: .repeating, isActive: feed.heartRate > 0)
                Text(feed.heartRate > 0 ? "\(Int(feed.heartRate))" : "--")
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Siris.ink)
                    .contentTransition(.numericText())
                Text("bpm").foregroundStyle(Siris.ink3)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    // 0.5.0: active calories, as Apple counts them for a strength workout on the Watch
                    if feed.energy > 0 {
                        Label("\(Int(feed.energy.rounded())) kcal", systemImage: "flame.fill")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Siris.warning)
                            .contentTransition(.numericText())
                    }
                    if let avg = feed.averageHeartRate { Text("avg \(Int(avg))") }
                    if let top = feed.maxHeartRate { Text("max \(Int(top))") }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Siris.ink2)
            }
            .animation(.snappy, value: feed.heartRate)
            if feed.beats.count > 1 {
                Chart(feed.beats, id: \.at) { beat in
                    AreaMark(x: .value("Time", beat.at), y: .value("bpm", beat.bpm))
                        .foregroundStyle(LinearGradient(colors: [Siris.critical.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", beat.at), y: .value("bpm", beat.bpm))
                        .foregroundStyle(Siris.critical)
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Siris.hairline)
                        AxisValueLabel().foregroundStyle(Siris.ink3)
                    }
                }
                .frame(height: 110)
            } else {
                Text("Heart rate from the Watch shows here as it comes in.").font(.footnote).foregroundStyle(Siris.ink3)
            }
        }
        .glassCard()
    }
}

private struct RestCard: View {
    let rest: Workout.Rest

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "timer").font(.title2).foregroundStyle(Siris.mint)
            VStack(alignment: .leading, spacing: 2) {
                Text("RESTING").font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink3)
                Text(timerInterval: Countdown.range(to: rest.until), countsDown: true)
                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Siris.mint)
                if !rest.next.isEmpty { Text("Next: \(rest.next)").font(.footnote).foregroundStyle(Siris.ink2) }
            }
        }
        .glassCard()
    }
}

private struct CurrentCard: View {
    let workout: Workout
    let exercise: PlanExercise
    let unit: String

    private var logged: [SetLog] { workout.entries.indices.contains(workout.exerciseIndex) ? workout.entries[workout.exerciseIndex].sets : [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NOW").font(.caption2.weight(.semibold)).foregroundStyle(Siris.accent)
            Text(exercise.name).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(Siris.ink)
            Text("Set \(min(workout.setsDone + 1, exercise.sets)) of \(exercise.sets) · \(GymFormat.plan(exercise, unit: unit))")
                .font(.subheadline).foregroundStyle(Siris.ink2)
            ForEach(0..<exercise.sets, id: \.self) { i in
                HStack {
                    Text("\(i + 1)").font(.footnote.monospacedDigit().weight(.bold)).frame(width: 22)
                        .foregroundStyle(i < logged.count ? Siris.accentInk : Siris.ink3)
                        .background(Circle().fill(i < logged.count ? Siris.mint : Siris.glassFill).frame(width: 22, height: 22))
                    if i < logged.count {
                        Text(SetText.of(logged[i], unit: unit)).monospacedDigit().foregroundStyle(Siris.ink)
                    } else {
                        Text(i == logged.count ? "Up next" : "—").foregroundStyle(i == logged.count ? Siris.accent : Siris.ink3)
                    }
                    Spacer()
                    if i < logged.count { Image(systemName: "checkmark").foregroundStyle(Siris.mint) }
                }
                .font(.subheadline)
            }
            if let why = exercise.suggest?.why, !why.isEmpty {
                Text(why).font(.caption).foregroundStyle(Siris.ink3)
            }
        }
        .glassCard()
        .animation(.snappy, value: logged.count)
    }
}

private struct ExercisesCard: View {
    let workout: Workout
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("EXERCISES").font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink3)
            ForEach(Array(workout.exercises.enumerated()), id: \.offset) { i, ex in
                let done = workout.entries[i].sets.count
                HStack {
                    Image(systemName: done >= ex.sets ? "checkmark.circle.fill" : i == workout.exerciseIndex ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(done >= ex.sets ? Siris.mint : i == workout.exerciseIndex ? Siris.accent : Siris.ink3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ex.name).foregroundStyle(Siris.ink)
                        Text(done > 0 ? workout.entries[i].sets.map { SetText.of($0, unit: unit) }.joined(separator: " · ") : GymFormat.plan(ex, unit: unit))
                            .font(.caption).foregroundStyle(Siris.ink3).lineLimit(2)
                    }
                    Spacer()
                    Text("\(done)/\(ex.sets)").font(.caption.monospacedDigit()).foregroundStyle(Siris.ink2)
                }
            }
        }
        .glassCard()
    }
}

private struct EndedCard: View {
    let feed: LiveWorkoutFeed
    let workout: Workout
    let unit: String
    let close: () -> Void
    var openInGym: () -> Void = {}
    /// 0.7.0: tap the card to see every exercise and set.
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 54)).foregroundStyle(Siris.mint)
                Text("Workout done").font(.system(.title2, design: .rounded).weight(.bold))
                Text(workout.plan?.title ?? "Workout").foregroundStyle(Siris.ink2)
                HStack(spacing: 0) {
                    Stat(title: "Sets") { Text("\(workout.setsLogged)") }
                    Stat(title: "Volume") { Text("\(Int(workout.volume)) \(unit)") }
                    if let avg = feed.averageHeartRate { Stat(title: "Avg HR") { Text("\(Int(avg))") } }
                }
                Label(expanded ? "Hide the sets" : "Tap to see every set", systemImage: expanded ? "chevron.up" : "chevron.down")
                    .font(.footnote).foregroundStyle(Siris.accent)
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(expanded ? "Hides the sets" : "Shows every exercise and set")
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(workout.entries.enumerated()), id: \.offset) { i, entry in
                        if !entry.sets.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(workout.exercises.indices.contains(i) ? workout.exercises[i].name : entry.exercise).font(.subheadline.weight(.semibold)).foregroundStyle(Siris.ink)
                                ForEach(Array(entry.sets.enumerated()), id: \.offset) { n, set in
                                    Text("Set \(n + 1): \(SetText.of(set, unit: unit))").font(.caption.monospacedDigit()).foregroundStyle(Siris.ink2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            Text("Saved to SirisGym through your iPhone.").font(.footnote).foregroundStyle(Siris.ink3)
            HStack {
                Button("Open in SirisGym", action: openInGym).buttonStyle(SirisButtonStyle())
                Button("Close", action: close).buttonStyle(SirisButtonStyle(tint: Siris.mint))
            }
        }
        .glassCard()
    }
}

enum SetText {
    /// "80 × 8", "BW × 12".
    static func of(_ set: SetLog, unit: String) -> String {
        let w = set.weight.map { "\(GymFormat.number($0)) \(unit)" } ?? "BW"
        if let s = set.seconds { return "\(w) · \(s) s" }
        return "\(w) × \(set.reps.map(String.init) ?? "–")"
    }
}

/// Over SirisOS while a workout runs: tap to open the live screen again.
struct LivePill: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let workout = model.live.workout, !model.showingLive {
            Button { model.showingLive = true } label: {
                HStack(spacing: 10) {
                    Circle().fill(Siris.critical).frame(width: 8, height: 8)
                    Text(workout.current?.name ?? workout.plan?.title ?? "Workout").lineLimit(1)
                    if model.live.heartRate > 0 {
                        Label("\(Int(model.live.heartRate))", systemImage: "heart.fill")
                            .foregroundStyle(Siris.zone(model.live.heartRate))
                            .monospacedDigit()
                    }
                    if model.live.energy > 0 {
                        Label("\(Int(model.live.energy.rounded()))", systemImage: "flame.fill")
                            .foregroundStyle(Siris.warning)
                            .monospacedDigit()
                    }
                    Text(workout.startedAt, style: .timer).monospacedDigit().foregroundStyle(Siris.accent)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Siris.ink)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(Siris.glassFill).background(.ultraThinMaterial, in: Capsule()))
                .overlay(Capsule().strokeBorder(Siris.rimHigh, lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            }
            .padding(.bottom, 90)  // above SirisOS's dock
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
