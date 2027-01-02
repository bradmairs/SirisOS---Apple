import HealthKit
import SwiftUI
import SirisKit

/// SirisOS's home screen (0.31.0), the workout while it runs, or what was just finished. Today's plan and Start have a page.
struct WatchRootView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        if model.workout != nil {
            WorkoutView()
        } else if let finished = model.finished {
            FinishedView(session: finished)
        } else {
            WristHome()
        }
    }
}

struct StartView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let plan = model.plan {
                    Text(plan.title)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(Siris.ink)
                        .lineLimit(2).minimumScaleFactor(0.7)
                    Text("\(plan.exercises.count) exercises · \(plan.exercises.reduce(0) { $0 + $1.sets }) sets")
                        .font(.caption2).foregroundStyle(Siris.ink3)
                    Button {
                        Task { await model.start() }
                    } label: {
                        Label("Start", systemImage: "play.fill")
                    }
                    .buttonStyle(SirisButtonStyle())
                    ForEach(Array(plan.exercises.enumerated()), id: \.offset) { i, ex in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1)").font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(Siris.accent)
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ex.name).font(.footnote.weight(.semibold)).lineLimit(2)
                                Text(GymFormat.plan(ex, unit: model.unit)).font(.caption2).foregroundStyle(Siris.ink2)
                            }
                        }
                        .glassCard(radius: 14, padding: 8)
                    }
                } else {
                    Image(systemName: "iphone.radiowaves.left.and.right").font(.title2).foregroundStyle(Siris.accent)
                    Text("Open SirisOS on your iPhone to send today's workout here.")
                        .font(.footnote).foregroundStyle(Siris.ink2)
                }
            }
        }
        .navigationTitle("SETSTRA")
        .containerBackground(Siris.glow(), for: .navigation)
    }
}

struct FinishedView: View {
    @EnvironmentObject var model: WatchModel
    let session: GymSession
    @State private var effort: Double = 5
    @State private var saved: Bool?

    private var sets: Int { session.entries.reduce(0) { $0 + $1.sets.count } }
    private var rating: Int { Int(effort.rounded()) }
    private var canRate: Bool { model.health.lastWorkout != nil && saved == nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(Siris.mint)
                    .symbolEffect(.bounce, value: session.id)
                Text(session.title).font(.system(.headline, design: .rounded)).multilineTextAlignment(.center)
                Text("\(session.entries.count) exercises · \(sets) sets").font(.footnote).foregroundStyle(Siris.ink2)
                if let kcal = model.health.lastCalories, kcal.active >= 1 { CaloriesLine(active: kcal.active, total: kcal.total) }
                if canRate { rate }
                if saved == true { Text("Effort \(rating), \(EffortScale.word(rating)), saved to Fitness.").font(.caption2).foregroundStyle(Siris.mint) }
                if saved == false { Text("Couldn't save the effort (it needs watchOS 11).").font(.caption2).foregroundStyle(Siris.warning) }
                Text(session.entries.isEmpty ? "No sets were ticked, so nothing was saved." : "Sent to your iPhone, which saves it to SETSTRA.")
                    .font(.caption2).foregroundStyle(Siris.ink3).multilineTextAlignment(.center)
                Button("Done") {
                    model.health.forgetLastWorkout()
                    model.finished = nil
                }.buttonStyle(SirisButtonStyle(tint: Siris.mint))
            }
        }
        .containerBackground(Siris.glow(Siris.mint), for: .navigation)
    }

    /// 0.7.0: how hard was it, 1 to 10 on the Digital Crown, as the Workout app asks.
    private var rate: some View {
        VStack(spacing: 4) {
            Text("How hard was it?").font(.footnote.weight(.semibold))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(rating)").font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(EffortScale.color(rating))
                    .contentTransition(.numericText())
                Text(EffortScale.word(rating)).font(.caption).foregroundStyle(Siris.ink2)
            }
            .focusable()
            .digitalCrownRotation($effort, from: 1, through: 10, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            HStack(spacing: 2) {
                ForEach(1...10, id: \.self) { i in
                    Capsule().fill(i <= rating ? EffortScale.color(rating) : Siris.ink3.opacity(0.3)).frame(height: 5)
                        .onTapGesture { effort = Double(i) }
                }
            }
            Button("Save effort") {
                Task { saved = await model.health.rateEffort(rating) }
            }
            .buttonStyle(SirisButtonStyle())
        }
        .animation(.snappy, value: rating)
    }
}

/// Apple's effort scale: 1-3 easy, 4-6 moderate, 7-8 hard, 9-10 all out.
enum EffortScale {
    static func word(_ score: Int) -> String {
        switch score {
        case ...3: return "Easy"
        case 4...6: return "Moderate"
        case 7...8: return "Hard"
        default: return "All out"
        }
    }

    static func color(_ score: Int) -> Color {
        switch score {
        case ...3: return Siris.mint
        case 4...6: return Siris.accent
        case 7...8: return Siris.warning
        default: return Siris.critical
        }
    }
}
