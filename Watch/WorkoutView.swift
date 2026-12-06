import SwiftUI
import SirisKit

/// The workout: swipe between the controls, the set and the exercise list.
struct WorkoutView: View {
    @EnvironmentObject var model: WatchModel
    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            ControlsView().tag(-1)
            SetView().tag(0)
            ExerciseListView(onPick: { page = 0 }).tag(1)
        }
        .tabViewStyle(.page)
        .containerBackground(Siris.glow(resting ? Siris.mint : Siris.accentStrong), for: .tabView)
        .navigationBarBackButtonHidden(true)
    }

    private var resting: Bool { (model.workout?.rest?.until ?? .distantPast) > Date() }
}

/// The next set: weight on the Digital Crown, reps with + and −, then Done. Between sets, the rest.
struct SetView: View {
    @EnvironmentObject var model: WatchModel
    @State private var weight: Double = 0
    @State private var reps: Int = 10

    private var step: Double { model.unit == "lb" ? 5 : 2.5 }

    var body: some View {
        if let workout = model.workout {
            if let rest = workout.rest, rest.until > Date() {
                RestView(rest: rest, heartRate: model.health.heartRate, energy: model.health.energy)
            } else if let ex = workout.current {
                content(workout, ex)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(Siris.mint)
                    Text("All sets done").font(.headline)
                    Text("Swipe right to finish.").font(.footnote).foregroundStyle(Siris.ink2)
                }
            }
        }
    }

    private func content(_ workout: Workout, _ ex: PlanExercise) -> some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                SetDots(done: workout.setsDone, of: ex.sets)
                Spacer()
                HeartRateLabel(bpm: model.health.heartRate, energy: model.health.energy)
            }
            Text(ex.name)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Siris.ink)
                .lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(weight > 0 ? GymFormat.number(weight) : "BW")
                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Siris.accent)
                    .contentTransition(.numericText())
                if weight > 0 { Text(model.unit).font(.caption).foregroundStyle(Siris.ink3) }
                Spacer()
                Image(systemName: "digitalcrown.arrow.clockwise").font(.caption2).foregroundStyle(Siris.ink3)
            }
            .focusable()
            .digitalCrownRotation($weight, from: 0, through: 500, by: step, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            HStack(spacing: 6) {
                RoundButton(symbol: "minus") { reps = max(0, reps - 1) }
                Text("\(reps)").font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                    .frame(minWidth: 34)
                    .contentTransition(.numericText())
                Text("reps").font(.caption2).foregroundStyle(Siris.ink3)
                RoundButton(symbol: "plus") { reps += 1 }
            }
            Button {
                Haptics.setDone()
                model.logSet(weight: weight > 0 ? weight : nil, reps: reps)
            } label: {
                Label("Done", systemImage: "checkmark")
            }
            .buttonStyle(SirisButtonStyle(tint: Siris.mint))
        }
        .padding(.horizontal, 4)
        .animation(.snappy, value: reps)
        .animation(.snappy, value: weight)
        .onAppear { reset(workout) }
        .onChange(of: "\(workout.exerciseIndex)-\(workout.setsDone)") { _, _ in
            if let w = model.workout { reset(w) }
        }
    }

    private func reset(_ workout: Workout) {
        weight = workout.nextWeight ?? 0
        reps = workout.nextReps
    }
}

struct SetDots: View {
    let done: Int
    let of: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(of, done), id: \.self) { i in
                Capsule()
                    .fill(i < done ? Siris.mint : i == done ? Siris.accent : Siris.ink3.opacity(0.4))
                    .frame(width: i == done ? 14 : 6, height: 6)
            }
        }
        .accessibilityLabel("Set \(done + 1) of \(of)")
    }
}

struct RoundButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 34, height: 34)
        }
        .buttonStyle(.plain)
        .background(Circle().fill(Siris.glassFill))
        .overlay(Circle().strokeBorder(Siris.rimHigh, lineWidth: 1))
    }
}

struct RestView: View {
    @EnvironmentObject var model: WatchModel
    let rest: Workout.Rest
    let heartRate: Double
    var energy: Double = 0
    @State private var total: TimeInterval = 90

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, rest.until.timeIntervalSince(context.date))
                    Circle().stroke(Siris.mint.opacity(0.18), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: total > 0 ? left / total : 0)
                        .stroke(Siris.mint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: left)
                }
                VStack(spacing: 0) {
                    Text("REST").font(.system(size: 10, weight: .semibold)).foregroundStyle(Siris.ink3)
                    Text(timerInterval: Date()...rest.until, countsDown: true)
                        .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Siris.mint)
                    HeartRateLabel(bpm: heartRate, energy: energy)
                }
            }
            .frame(width: 112, height: 112)
            if !rest.next.isEmpty {
                Text("Next: \(rest.next)").font(.caption2).foregroundStyle(Siris.ink2).lineLimit(1).minimumScaleFactor(0.7)
            }
            Button("Skip rest") { model.skipRest() }
                .font(.footnote)
                .buttonStyle(.plain)
                .foregroundStyle(Siris.accent)
        }
        .onAppear { total = max(1, rest.until.timeIntervalSinceNow) }
        // Back to the set when the rest runs out.
        .task(id: rest.until) {
            let wait = rest.until.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            if !Task.isCancelled { model.objectWillChange.send() }
        }
    }
}

struct HeartRateLabel: View {
    let bpm: Double
    /// 0.5.0: active calories so far, beside the heart rate.
    var energy: Double = 0

    var body: some View {
        HStack(spacing: 6) {
            if energy >= 1 {
                HStack(spacing: 1) {
                    Image(systemName: "flame.fill")
                    Text("\(Int(energy.rounded()))").monospacedDigit()
                }
                .foregroundStyle(Siris.warning)
            }
            if bpm > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "heart.fill").symbolEffect(.pulse, options: .repeating)
                    Text("\(Int(bpm))").monospacedDigit()
                }
                .foregroundStyle(Siris.zone(bpm))
            }
        }
        .font(.system(.caption, design: .rounded).weight(.semibold))
    }
}

struct ExerciseListView: View {
    @EnvironmentObject var model: WatchModel
    let onPick: () -> Void

    var body: some View {
        List {
            if let workout = model.workout {
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { i, ex in
                    Button {
                        model.jump(to: i)
                        onPick()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ex.name).lineLimit(2).foregroundStyle(i == workout.exerciseIndex ? Siris.accent : Siris.ink)
                                SetDots(done: workout.entries[i].sets.count, of: ex.sets)
                            }
                            Spacer()
                            if workout.entries[i].sets.count >= ex.sets { Image(systemName: "checkmark.circle.fill").foregroundStyle(Siris.mint) }
                        }
                    }
                    .listRowBackground(RoundedRectangle(cornerRadius: 14).fill(Siris.glassFill))
                }
            }
        }
    }
}

struct ControlsView: View {
    @EnvironmentObject var model: WatchModel
    @State private var confirmDiscard = false

    var body: some View {
        VStack(spacing: 8) {
            if let w = model.workout {
                Text(w.startedAt, style: .timer)
                    .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(Siris.accent)
                Text("\(w.setsLogged) of \(w.setsPlanned) sets").font(.caption2).foregroundStyle(Siris.ink3)
            }
            Button {
                Task { await model.finish() }
            } label: {
                Label("Finish", systemImage: "flag.checkered")
            }
            .buttonStyle(SirisButtonStyle(tint: Siris.mint))
            HStack {
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .tint(Siris.accent)
                Button(role: .destructive) { confirmDiscard = true } label: { Image(systemName: "xmark") }
                    .tint(Siris.critical)
            }
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) { Task { await model.discard() } }
        }
    }
}
