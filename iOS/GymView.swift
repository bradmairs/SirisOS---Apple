import SwiftUI
import SirisKit

/// SirisGym on the iPhone (restyled in 0.4.0 to match SirisOS): the workout running on the Watch, today's plan (sent
/// on to the Watch), workouts waiting to be saved, and recent ones.
struct GymView: View {
    @EnvironmentObject var model: AppModel
    @State private var overview: GymOverview?
    @State private var plan: GymPlan?
    @State private var problem: String?
    @State private var loading = false

    private var unit: String { overview?.settings.unit ?? model.gymUnit }

    var body: some View {
        ZStack {
            Siris.wallpaper
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if let compatibility = model.compatibility {
                        Note(text: compatibility, symbol: "arrow.triangle.2.circlepath", color: Siris.warning)
                    }
                    if let problem { Note(text: problem, symbol: "exclamationmark.triangle", color: Siris.critical) }
                    if let notice = model.notice { Note(text: notice, symbol: "checkmark.circle", color: Siris.mint) }
                    if let live = model.live.workout { liveCard(live) }
                    if let plan { planCard(plan) } else if overview != nil {
                        Note(text: "No active routine. Choose one in SirisGym in SirisOS.", symbol: "list.bullet.rectangle", color: Siris.ink2)
                    } else if loading {
                        ProgressView().tint(Siris.accent).frame(maxWidth: .infinity).padding(30)
                    }
                    if model.waiting > 0 { outboxCard }
                    if let recent = overview?.recent, !recent.isEmpty { recentCard(recent) }
                }
                .padding(16)
            }
            .refreshable { await load() }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .environment(\.colorScheme, .dark)
        .tint(Siris.accent)
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("FITNESS").font(.caption.weight(.semibold)).foregroundStyle(Siris.accent)
                Text("SirisGym").font(.system(.largeTitle, design: .rounded).weight(.bold)).foregroundStyle(Siris.ink)
            }
            Spacer()
            if let streak = overview?.streak_weeks, streak > 0 {
                Label("\(streak) wk", systemImage: "flame.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Siris.warning)
            }
        }
    }

    private func liveCard(_ workout: Workout) -> some View {
        Button { model.showingLive = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "applewatch.radiowaves.left.and.right").font(.title2).foregroundStyle(Siris.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("LIVE ON YOUR WATCH").font(.caption2.weight(.semibold)).foregroundStyle(Siris.critical)
                    Text(workout.current?.name ?? workout.plan?.title ?? "Workout").font(.headline).foregroundStyle(Siris.ink)
                    Text("\(workout.setsLogged) of \(workout.setsPlanned) sets").font(.caption).foregroundStyle(Siris.ink2)
                }
                Spacer()
                if model.live.heartRate > 0 {
                    Label("\(Int(model.live.heartRate))", systemImage: "heart.fill")
                        .font(.title3.monospacedDigit().weight(.bold))
                        .foregroundStyle(Siris.zone(model.live.heartRate))
                }
            }
            .glassCard()
        }
        .buttonStyle(.plain)
    }

    private func planCard(_ plan: GymPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TODAY").font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink3)
            Text(plan.title).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(Siris.ink)
            if let note = plan.mode_note { Text(note).font(.footnote).foregroundStyle(Siris.warning) }
            ForEach(Array(plan.exercises.enumerated()), id: \.offset) { i, ex in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(i + 1)")
                        .font(.footnote.monospacedDigit().weight(.bold))
                        .foregroundStyle(Siris.accentInk)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Siris.accent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ex.name).font(.headline).foregroundStyle(Siris.ink)
                        Text(GymFormat.plan(ex, unit: unit)).font(.subheadline).foregroundStyle(Siris.ink2)
                        if let why = ex.suggest?.why, !why.isEmpty {
                            Text(why).font(.caption).foregroundStyle(Siris.ink3)
                        }
                    }
                }
                if i < plan.exercises.count - 1 { Divider().overlay(Siris.hairline) }
            }
            Label("Sent to your Watch. Open SirisGym there and tap Start: it shows here live.", systemImage: "applewatch")
                .font(.footnote).foregroundStyle(Siris.ink3)
        }
        .glassCard()
    }

    private var outboxCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.waiting == 1 ? "1 workout waiting to save" : "\(model.waiting) workouts waiting to save", systemImage: "tray.and.arrow.up")
                .foregroundStyle(Siris.warning)
            Text("Workouts from the Watch are kept here until SirisOS can be reached.").font(.footnote).foregroundStyle(Siris.ink3)
            Button("Try now") { Task { await model.flush() } }.buttonStyle(SirisButtonStyle())
        }
        .glassCard()
    }

    private func recentCard(_ recent: [GymOverview.Recent]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("RECENT").font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink3)
            ForEach(recent) { s in
                HStack {
                    Image(systemName: "dumbbell.fill").foregroundStyle(Siris.mint)
                    Text(s.title).foregroundStyle(Siris.ink)
                    Spacer()
                    Text(String(s.started_at.prefix(10))).font(.caption.monospacedDigit()).foregroundStyle(Siris.ink3)
                }
            }
        }
        .glassCard()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let o = try await model.api.gymOverview()
            overview = o
            model.gymUnit = o.settings.unit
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
        } catch is CancellationError {
            return  // 0.4.1: SwiftUI started the load twice and cancelled one: not a problem to show
        } catch {
            problem = error.localizedDescription
        }
        await model.flush()
    }
}

private struct Note: View {
    let text: String
    let symbol: String
    let color: Color

    var body: some View {
        Label(text, systemImage: symbol).font(.subheadline).foregroundStyle(color).glassCard(radius: 18, padding: 12)
    }
}
