import SwiftUI
import SirisKit

/// Today's plan and Start, the workout while it runs, or what was just finished.
struct WatchRootView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        if model.workout != nil {
            WorkoutView()
        } else if let finished = model.finished {
            FinishedView(session: finished)
        } else {
            StartView()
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
        .navigationTitle("SirisGym")
        .containerBackground(Siris.glow(), for: .navigation)
    }
}

struct FinishedView: View {
    @EnvironmentObject var model: WatchModel
    let session: GymSession

    private var sets: Int { session.entries.reduce(0) { $0 + $1.sets.count } }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(Siris.mint)
                    .symbolEffect(.bounce, value: session.id)
                Text(session.title).font(.system(.headline, design: .rounded)).multilineTextAlignment(.center)
                Text("\(session.entries.count) exercises · \(sets) sets").font(.footnote).foregroundStyle(Siris.ink2)
                Text(session.entries.isEmpty ? "No sets were ticked, so nothing was saved." : "Sent to your iPhone, which saves it to SirisGym.")
                    .font(.caption2).foregroundStyle(Siris.ink3).multilineTextAlignment(.center)
                Button("Done") { model.finished = nil }.buttonStyle(SirisButtonStyle(tint: Siris.mint))
            }
        }
        .containerBackground(Siris.glow(Siris.mint), for: .navigation)
    }
}
