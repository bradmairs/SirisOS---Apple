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
    @State private var typing = false
    @State private var pending: Task<Void, Never>?

    private var step: Double { model.unit == "lb" ? 5 : 2.5 }

    var body: some View {
        if let workout = model.workout {
            if let rest = workout.rest, rest.until > Date() {
                RestView(rest: rest, upNext: workout.upNext(unit: model.unit), heartRate: model.health.heartRate, energy: model.health.energy)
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
            .contentShape(Rectangle())
            .onTapGesture { typing = true }  // 0.6.0: tap the weight to type it
            .focusable()
            .digitalCrownRotation($weight, from: 0, through: 500, by: step, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .accessibilityHint("Turn the Digital Crown, or tap to type the weight")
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
        .sheet(isPresented: $typing) {
            NumberPad(title: model.unit, start: weight, decimals: true) { typed in weight = min(max(typed, 0), 500) }
        }
        .onAppear { reset(workout) }
        // 0.8.0: the phone's numbers for this set changed (typed there): show them.
        .onChange(of: "\(workout.exerciseIndex)-\(workout.setsDone)-\(workout.nextWeight ?? -1)-\(workout.nextReps)") { _, _ in
            if let w = model.workout { reset(w) }
        }
        // 0.8.0: numbers turned here go into the same set on the phone, once you stop turning.
        .onChange(of: "\(weight)-\(reps)") { _, _ in
            pending?.cancel()
            pending = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard !Task.isCancelled, let w = model.workout else { return }
                if (w.nextWeight ?? 0) != weight || w.nextReps != reps { model.setNext(weight: weight > 0 ? weight : nil, reps: reps) }
            }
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
        // 0.6.0: the whole circle is the button. A plain button only takes taps on what it draws, and "minus" is a
        // thin line, so taps on it mostly missed.
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Siris.glassFill))
                .overlay(Circle().strokeBorder(Siris.rimHigh, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "minus" ? "One rep fewer" : symbol == "plus" ? "One rep more" : symbol)
    }
}

struct RestView: View {
    @EnvironmentObject var model: WatchModel
    let rest: Workout.Rest
    /// 0.12.6: the next exercise, and the set with its weight and reps.
    var upNext: UpNext?
    let heartRate: Double
    var energy: Double = 0
    @State private var total: TimeInterval = 90

    var body: some View {
        // 0.6.0: only REST and the time inside the ring, sized to fit; heart rate and calories go under it, where they
        // used to run over the numbers.
        VStack(spacing: 3) {
            ZStack {
                // 0.12.1: the track and the countdown in their own ZStack. Two views straight inside a TimelineView are
                // laid out one above the other, not on top of each other, which put the track at the top with REST in it
                // and the countdown ring down over the time.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, rest.until.timeIntervalSince(context.date))
                    ZStack {
                        Circle().stroke(Siris.mint.opacity(0.18), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: total > 0 ? left / total : 0)
                            .stroke(LinearGradient(colors: [Siris.mintDeep, Siris.mint, Siris.mintLight], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: left)
                    }
                    .padding(3)
                }
                VStack(spacing: 0) {
                    Text("REST").font(.system(size: 10, weight: .semibold)).foregroundStyle(Siris.ink3)
                    Text(timerInterval: Countdown.range(to: rest.until), countsDown: true)
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Siris.mint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 72)
                }
            }
            .frame(width: 96, height: 96)
            HeartRateLabel(bpm: heartRate, energy: energy)
            if let upNext {
                VStack(spacing: 0) {
                    Text(upNext.exercise).font(.footnote.weight(.semibold)).foregroundStyle(Siris.ink)
                    Text(upNext.set).font(.caption2.monospacedDigit()).foregroundStyle(Siris.ink2)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            } else if !rest.next.isEmpty {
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
                if model.health.energy >= 1 {
                    // 0.9.0: both of Apple's figures for a Traditional Strength Training workout, as the Workout app shows.
                    CaloriesLine(active: model.health.energy, total: model.health.totalEnergy)
                }
                if !model.health.isLive {
                    // 0.6.0: without a running Health workout, watchOS goes back to the watch face.
                    Button { Task { await model.keepOpen() } } label: {
                        Label("Keep on screen", systemImage: "exclamationmark.triangle.fill").font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Siris.warning)
                }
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

/// 0.6.0: type a number with a keypad: tap the weight on the set.
struct NumberPad: View {
    let title: String
    let start: Double
    var decimals = true
    let onDone: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "⌫"]

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(text.isEmpty ? "0" : text)
                    .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(text.isEmpty ? Siris.ink3 : Siris.accent)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(title).font(.caption2).foregroundStyle(Siris.ink3)
                Spacer()
                Button {
                    onDone(Double(text) ?? 0)
                    dismiss()
                } label: { Image(systemName: "checkmark").font(.body.weight(.bold)) }
                .buttonStyle(.plain)
                .foregroundStyle(Siris.mint)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
                .accessibilityLabel("Use this weight")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(keys, id: \.self) { key in
                    Button { press(key) } label: {
                        Text(key).font(.system(.body, design: .rounded).weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Siris.glassFill))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(key == "." && (!decimals || text.contains(".")))
                    .accessibilityLabel(key == "⌫" ? "Delete" : key)
                }
            }
        }
        .padding(.horizontal, 2)
        .onAppear { text = start > 0 ? GymFormat.number(start) : "" }
    }

    private func press(_ key: String) {
        switch key {
        case "⌫": if !text.isEmpty { text.removeLast() }
        case ".": text = text.isEmpty ? "0." : text + "."
        default:
            if text == "0" { text = key } else if text.count < 6 { text += key }
        }
    }
}

/// Active and total calories (0.9.0), the two the Workout app shows for Traditional Strength Training.
struct CaloriesLine: View {
    let active: Double
    let total: Double

    var body: some View {
        HStack(spacing: 8) {
            Label("\(Int(active.rounded()))", systemImage: "flame.fill").foregroundStyle(Siris.warning)
            if total > active { Text("\(Int(total.rounded())) total").foregroundStyle(Siris.ink2) }
        }
        .font(.caption2.monospacedDigit())
        .accessibilityLabel("\(Int(active.rounded())) active calories, \(Int(total.rounded())) total")
    }
}
