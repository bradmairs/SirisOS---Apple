import SwiftUI
import SirisKit

/// Today's SirisGym plan, sent on to the Watch, and workouts waiting to be saved.
struct GymView: View {
    @EnvironmentObject var model: AppModel
    @State private var overview: GymOverview?
    @State private var plan: GymPlan?
    @State private var problem: String?
    @State private var loading = false

    private var unit: String { overview?.settings.unit ?? "kg" }

    var body: some View {
        List {
            if let compatibility = model.compatibility {
                Section { Label(compatibility, systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.orange) }
            }
            if let problem {
                Section { Text(problem).foregroundStyle(.red) }
            }
            if let notice = model.notice {
                Section { Text(notice).foregroundStyle(.green) }
            }
            if let plan {
                Section {
                    if let note = plan.mode_note { Text(note).font(.footnote).foregroundStyle(.orange) }
                    ForEach(Array(plan.exercises.enumerated()), id: \.offset) { _, ex in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.name).font(.headline)
                            Text(GymFormat.plan(ex, unit: unit)).font(.subheadline).foregroundStyle(.secondary)
                            if let why = ex.suggest?.why, !why.isEmpty {
                                Text(why).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(plan.title)
                } footer: {
                    Text("Sent to your Watch. Open SirisGym there and tap Start.")
                }
            } else if overview != nil {
                Section { Text("No active routine. Choose one in SirisGym in SirisOS.") }
            } else if loading {
                Section { ProgressView() }
            }
            if model.waiting > 0 {
                Section {
                    Label(model.waiting == 1 ? "1 workout waiting to save" : "\(model.waiting) workouts waiting to save", systemImage: "tray.and.arrow.up")
                    Button("Try now") { Task { await model.flush() } }
                } footer: {
                    Text("Workouts from the Watch are kept here until SirisOS can be reached.")
                }
            }
            if let recent = overview?.recent, !recent.isEmpty {
                Section("Recent") {
                    ForEach(recent) { s in
                        VStack(alignment: .leading) {
                            Text(s.title)
                            Text(String(s.started_at.prefix(10))).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("SirisGym")
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let o = try await model.api.gymOverview()
            overview = o
            if let active = o.active {
                let p = try await model.api.gymPlan(routine: active.routine, day: active.next_day)
                plan = p
                model.watch.send(plan: p, unit: o.settings.unit)
            } else {
                plan = nil
                model.watch.send(plan: nil, unit: o.settings.unit)
            }
            problem = nil
        } catch APIError.unpaired {
            await model.lostPairing()
            return
        } catch {
            problem = error.localizedDescription
        }
        await model.flush()
    }
}
