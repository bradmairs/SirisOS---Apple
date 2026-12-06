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
        List {
            if let plan = model.plan {
                Section {
                    Button {
                        Task { await model.start() }
                    } label: {
                        Label("Start", systemImage: "play.fill").font(.headline)
                    }
                    .tint(.green)
                } header: {
                    Text(plan.title)
                }
                Section {
                    ForEach(Array(plan.exercises.enumerated()), id: \.offset) { _, ex in
                        VStack(alignment: .leading) {
                            Text(ex.name).lineLimit(2)
                            Text(GymFormat.plan(ex, unit: model.unit)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("Open SirisOS on your iPhone to send today's workout here.")
                    .font(.footnote)
            }
        }
        .navigationTitle("SirisGym")
    }
}

struct FinishedView: View {
    @EnvironmentObject var model: WatchModel
    let session: GymSession

    private var sets: Int { session.entries.reduce(0) { $0 + $1.sets.count } }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                Text(session.title).font(.headline).multilineTextAlignment(.center)
                Text("\(session.entries.count) exercises · \(sets) sets").font(.footnote)
                Text(session.entries.isEmpty ? "No sets were ticked, so nothing was saved." : "Sent to your iPhone, which saves it to SirisGym.")
                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Done") { model.finished = nil }
            }
        }
    }
}
