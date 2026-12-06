import SwiftUI
import SirisKit

/// The workout: swipe between the set, the exercise list and the controls.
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
        .navigationBarBackButtonHidden(true)
    }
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
                RestView(rest: rest, heartRate: model.health.heartRate)
            } else if let ex = workout.current {
                content(workout, ex)
            } else {
                Text("All sets done. Swipe right to finish.").font(.footnote).multilineTextAlignment(.center)
            }
        }
    }

    private func content(_ workout: Workout, _ ex: PlanExercise) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text("Set \(workout.setsDone + 1) of \(ex.sets)").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                HeartRateLabel(bpm: model.health.heartRate)
            }
            Text(ex.name).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
            Text(weight > 0 ? GymFormat.weight(weight, unit: model.unit) : "Bodyweight")
                .font(.title2.monospacedDigit())
                .focusable()
                .digitalCrownRotation($weight, from: 0, through: 500, by: step, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            HStack {
                Button { reps = max(0, reps - 1) } label: { Image(systemName: "minus") }
                Text("\(reps) reps").font(.body.monospacedDigit()).frame(minWidth: 60)
                Button { reps += 1 } label: { Image(systemName: "plus") }
            }
            .buttonStyle(.bordered)
            Button {
                Haptics.setDone()
                model.logSet(weight: weight > 0 ? weight : nil, reps: reps)
            } label: {
                Text("Done").frame(maxWidth: .infinity)
            }
            .tint(.green)
        }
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

struct RestView: View {
    @EnvironmentObject var model: WatchModel
    let rest: Workout.Rest
    let heartRate: Double

    var body: some View {
        VStack(spacing: 6) {
            Text("Rest").font(.caption).foregroundStyle(.secondary)
            Text(timerInterval: Date()...rest.until, countsDown: true)
                .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.cyan)
            if !rest.next.isEmpty { Text("Next: \(rest.next)").font(.caption2).lineLimit(2).multilineTextAlignment(.center) }
            HeartRateLabel(bpm: heartRate)
            Button("Skip") { model.skipRest() }
        }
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

    var body: some View {
        if bpm > 0 {
            Label("\(Int(bpm))", systemImage: "heart.fill").font(.caption2.monospacedDigit()).foregroundStyle(.red)
        }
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
                            VStack(alignment: .leading) {
                                Text(ex.name).lineLimit(2)
                                Text("\(workout.entries[i].sets.count) of \(ex.sets) sets").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if workout.entries[i].sets.count >= ex.sets { Image(systemName: "checkmark").foregroundStyle(.green) }
                        }
                    }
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
            Button {
                Task { await model.finish() }
            } label: {
                Label("Finish", systemImage: "checkmark")
            }
            .tint(.green)
            Button {
                model.undo()
            } label: {
                Label("Undo set", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) {
                confirmDiscard = true
            } label: {
                Label("Discard", systemImage: "xmark")
            }
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) { Task { await model.discard() } }
        }
    }
}
