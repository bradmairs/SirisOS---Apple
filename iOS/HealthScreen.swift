import Charts
import SwiftUI
import SirisKit

/// 0.26.0: Health, the app's own screen: Today, Sleep and Vitals from the last figures at once, then the new ones. It shows
/// in place of SirisOS's Health page, whose other tabs (Log, Habits, Mental health…) are in the menu.
struct HealthScreen: View {
    enum Part: String, CaseIterable, Identifiable {
        case today = "Today", sleep = "Sleep", vitals = "Vitals"
        var id: String { rawValue }
    }

    @ObservedObject var store: HealthStore
    /// SirisOS's page, for the menu. Without it (SirisOS can't be reached) there's a Done button instead.
    var web: WebShell?
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var part = Part.today

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Health")
                .toolbar { buttons }
                .background(Siris.wallpaper)
        }
        .environment(\.colorScheme, .dark)
        .task {
            while !Task.isCancelled {
                await store.load()
                try? await Task.sleep(nanoseconds: 300_000_000_000)
            }
        }
        .onChange(of: phase) { _, now in if now == .active { Task { await store.load() } } }
    }

    @ViewBuilder private var content: some View {
        if let board = store.board, board.available {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Part", selection: $part) { ForEach(Part.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                    if let problem = store.problem { stale(problem) }
                    switch part {
                    case .today: HealthToday(board: board)
                    case .sleep: HealthSleep(board: board)
                    case .vitals: HealthVitals(board: board)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable { await store.load() }
        } else if store.board?.guest == true {
            ContentUnavailableView("Health is hidden", systemImage: "eye.slash", description: Text("SirisOS is in guest mode."))
        } else if store.board != nil {
            again("No health data yet", store.board?.answered == false ? "SirisAI isn't answering." : "Connect Apple Health in this app's Settings.")
        } else if let problem = store.problem {
            again("Couldn't load Health", problem)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func again(_ title: String, _ why: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "heart.text.square")
        } description: {
            Text(why)
        } actions: {
            Button("Try again") { Task { await store.load() } }
        }
    }

    private func stale(_ problem: String) -> some View {
        let from = store.at.map { "From \($0.formatted(.relative(presentation: .named))). " } ?? ""
        return Label(from + problem, systemImage: "wifi.exclamationmark")
            .font(.footnote).foregroundStyle(Siris.warning).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ToolbarContentBuilder private var buttons: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let web {
                Menu {
                    Button { web.tap("/health?view=log") } label: { Label("Log", systemImage: "square.and.pencil") }
                    Button { web.tap("/health?view=habits") } label: { Label("Habits", systemImage: "checkmark.circle") }
                    Button { web.tap("/health?view=mind") } label: { Label("Mental health", systemImage: "brain.head.profile") }
                    Button { web.tap("/health?view=sleep") } label: { Label("More about sleep", systemImage: "bed.double") }
                    Button { web.tap("/fitness") } label: { Label("Fitness", systemImage: "figure.walk") }
                    Button { web.tap("/health?view=data") } label: { Label("Data", systemImage: "externaldrive") }
                    Divider()
                    Button { web.fullHealth = true } label: { Label("Full page", systemImage: "safari") }
                } label: { Label("More", systemImage: "ellipsis") }
            } else {
                Button("Done") { dismiss() }
            }
        }
    }
}

// MARK: Today

private struct HealthToday: View {
    let board: HealthBoard

    var body: some View {
        if let unwell = board.unwell {
            Label(unwell.line, systemImage: "medical.thermometer").font(.subheadline).foregroundStyle(Siris.warning)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        HealthCard("Readiness", "gauge.with.needle") {
            if let r = board.readiness {
                HStack(spacing: 16) {
                    HealthRing(score: r.score, word: r.band, tint: HealthLook.band(r.band))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.advice).foregroundStyle(Siris.ink)
                        Text(r.locked == true ? "Kept from this morning." : "Settles once last night's data is in.")
                            .font(.caption).foregroundStyle(Siris.ink3)
                    }
                }
                ForEach(r.contributors ?? []) { c in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(c.text).font(.subheadline).foregroundStyle(Siris.ink2)
                            Spacer(minLength: 8)
                            Text(HealthWords.figure(c.score)).font(.caption).foregroundStyle(Siris.ink3)
                        }
                        HealthBar(value: c.score / 100, tint: c.score >= 60 ? Siris.mint : Siris.warning)
                    }
                }
            } else {
                Text("No score yet: it needs last night's sleep or HRV.").foregroundStyle(Siris.ink3)
            }
        }
        if let e = board.energy {
            HealthCard("Energy", "battery.75percent") {
                HealthFigure(HealthWords.figure(e.now), "/ 100 · started at \(HealthWords.figure(e.start))",
                             tint: e.now >= 60 ? Siris.mint : e.now >= 30 ? Siris.warning : Siris.critical)
                HealthLine(points: (e.timeline ?? []).map(\.value), range: 0...100, label: "Energy since waking")
                if let summary = e.summary { Text(summary).font(.subheadline).foregroundStyle(Siris.ink2) }
            }
        }
        if let s = board.strain {
            HealthCard("Strain", "flame") {
                let target = s.target.count == 2 ? " · target \(HealthWords.figure(s.target[0])) to \(HealthWords.figure(s.target[1]))" : ""
                HealthFigure(HealthWords.figure(s.today), "/ 21" + target)
                HealthBar(value: s.today / 21, tint: Siris.accent)
                if let advice = s.advice, !advice.isEmpty { Text(advice).font(.subheadline).foregroundStyle(Siris.ink2) }
            }
        }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            if let sleep = board.sleep {
                HealthTile("Sleep", HealthWords.hours(sleep.last?.hours), sleep.score.map { "Score \(HealthWords.figure($0))" } ?? "Last night")
            }
            if let bed = board.bedtime { HealthTile("Tonight", HealthWords.clock(bed.bedtime) ?? bed.bedtime, "Lights out") }
            if let steps = board.activity?.steps { HealthTile("Steps", Int(steps.rounded()).formatted(), "Today") }
            if let minutes = board.activity?.exercise { HealthTile("Exercise", "\(Int(minutes.rounded())) min", "Today") }
        }
        if !board.trends.isEmpty {
            HealthCard("This week against your month", "chart.line.uptrend.xyaxis") {
                ForEach(board.trends) { t in
                    HStack {
                        Text(t.label).foregroundStyle(Siris.ink)
                        Spacer()
                        Text(t.line).foregroundStyle(t.good == true ? Siris.mint : t.good == false ? Siris.warning : Siris.ink3)
                    }
                    .font(.subheadline)
                }
            }
        }
        if !board.insights.isEmpty {
            HealthCard("What your data shows", "lightbulb") {
                ForEach(Array(board.insights.prefix(5).enumerated()), id: \.offset) { _, i in
                    Text(i.text).font(.subheadline).foregroundStyle(Siris.ink2).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

// MARK: Sleep

private struct HealthSleep: View {
    let board: HealthBoard

    var body: some View {
        if let sleep = board.sleep {
            HealthCard("Last night", "bed.double") {
                if let night = sleep.last {
                    HealthFigure(HealthWords.hours(night.hours), sleep.score.map { "score \(HealthWords.figure($0))" } ?? "")
                    if let a = HealthWords.clock(night.start), let b = HealthWords.clock(night.end) {
                        Text("\(a) to \(b)").font(.subheadline).foregroundStyle(Siris.ink2)
                    }
                    stages(night)
                } else {
                    Text("Nothing for last night yet.").foregroundStyle(Siris.ink3)
                }
            }
            if let nights = sleep.nights, nights.contains(where: { $0.hours != nil }) {
                HealthCard("The last fortnight", "chart.bar") {
                    Chart {
                        ForEach(nights.suffix(14)) { n in
                            BarMark(x: .value("Night", n.date), y: .value("Hours", n.hours ?? 0), width: .ratio(0.6))
                                .foregroundStyle((n.hours ?? 0) >= (sleep.need ?? 7.5) - 0.5 ? Siris.mint : Siris.accentStrong)
                                .cornerRadius(3)
                        }
                        if let need = sleep.need {
                            RuleMark(y: .value("Target", need)).foregroundStyle(Siris.ink3).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 150)
                    .accessibilityLabel("Hours asleep each night for a fortnight")
                    row("Average, 7 nights", HealthWords.hours(sleep.average))
                    if let need = sleep.need { row("Target", HealthWords.hours(need)) }
                    if let debt = sleep.debt { row("Owed, \(sleep.debtNights ?? 14) nights", HealthWords.hours(debt)) }
                }
            }
        } else {
            Text("No sleep recorded yet.").foregroundStyle(Siris.ink3)
        }
        if let bed = board.bedtime {
            HealthCard("Tonight", "moon") {
                HealthFigure(HealthWords.clock(bed.bedtime) ?? bed.bedtime, "lights out")
                if let text = bed.text { Text(text).font(.subheadline).foregroundStyle(Siris.ink2) }
            }
        }
    }

    @ViewBuilder private func stages(_ night: HealthBoard.Night) -> some View {
        let all: [(String, Double, Color)] = [("Deep", night.deep ?? 0, Siris.brain), ("Core", night.core ?? 0, Siris.accentStrong),
                                              ("REM", night.rem ?? 0, Siris.accent), ("Awake", night.awake ?? 0, Siris.warning)].filter { $0.1 > 0 }
        let total = all.reduce(0) { $0 + $1.1 }
        if total > 0 {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(all, id: \.0) { s in
                        Capsule().fill(s.2).frame(width: max(3, (geo.size.width - 6) * s.1 / total))
                    }
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            ForEach(all, id: \.0) { s in
                HStack {
                    Circle().fill(s.2).frame(width: 8, height: 8)
                    Text(s.0).foregroundStyle(Siris.ink2)
                    Spacer()
                    Text(HealthWords.hours(s.1)).foregroundStyle(Siris.ink)
                }
                .font(.subheadline)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Siris.ink2)
            Spacer()
            Text(value).foregroundStyle(Siris.ink)
        }
        .font(.subheadline)
    }
}

// MARK: Vitals

private struct HealthVitals: View {
    let board: HealthBoard

    var body: some View {
        let mornings = board.history.compactMap(\.score)
        if mornings.count > 2 {
            HealthCard("Readiness", "gauge.with.needle") {
                HealthLine(points: mornings, range: 0...100, label: "Readiness each morning", height: 110)
                Text("The last \(mornings.count) mornings").font(.caption).foregroundStyle(Siris.ink3)
            }
        }
        ForEach(board.vitals) { v in
            HealthCard(v.label, "waveform.path.ecg") {
                HealthFigure(HealthWords.figure(v.value), v.unit, tint: v.state == "normal" ? Siris.ink : Siris.warning)
                if let usual = v.baseline {
                    Text((v.state == "normal" ? "In your usual range, " : v.state == "high" ? "Above your usual " : "Below your usual ") + HealthWords.figure(usual))
                        .font(.subheadline).foregroundStyle(Siris.ink2)
                }
                HealthLine(points: (v.series ?? []).compactMap(\.value), range: nil, label: "\(v.label) lately")
            }
        }
        if let w = board.weight {
            HealthCard("Weight", "scalemass") {
                HealthFigure(HealthWords.figure(w.trend), "kg")
                Text(String(format: "%+.2f kg a week", w.perWeek) + (w.toGo.map { " · \(HealthWords.figure(abs($0))) kg to go" } ?? ""))
                    .font(.subheadline).foregroundStyle(Siris.ink2)
            }
        }
        if board.vitals.isEmpty, board.weight == nil { Text("No vitals yet.").foregroundStyle(Siris.ink3) }
    }
}

// MARK: Pieces

private enum HealthLook {
    static func band(_ band: String) -> Color {
        switch band {
        case "Primed": return Siris.mint
        case "Recover": return Siris.critical
        default: return Siris.warning
        }
    }
}

private struct HealthCard<Content: View>: View {
    let title: String
    let symbol: String
    let content: Content

    init(_ title: String, _ symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Siris.ink3)
            content
        }
        .glassCard()
    }
}

private struct HealthFigure: View {
    let figure: String
    let beside: String
    let tint: Color

    init(_ figure: String, _ beside: String, tint: Color = Siris.ink) {
        self.figure = figure
        self.beside = beside
        self.tint = tint
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(figure).font(.system(size: 34, weight: .semibold, design: .rounded)).foregroundStyle(tint)
            Text(beside).font(.subheadline).foregroundStyle(Siris.ink3)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HealthTile: View {
    let title: String
    let figure: String
    let under: String

    init(_ title: String, _ figure: String, _ under: String) {
        self.title = title
        self.figure = figure
        self.under = under
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Siris.ink3)
            Text(figure).font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(Siris.ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(under).font(.caption).foregroundStyle(Siris.ink3)
        }
        .glassCard(radius: 22, padding: 14)
        .accessibilityElement(children: .combine)
    }
}

private struct HealthBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Siris.hairline)
                Capsule().fill(tint).frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

private struct HealthRing: View {
    let score: Double
    let word: String
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(Siris.hairline, lineWidth: 10)
            Circle().trim(from: 0, to: min(max(score / 100, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(HealthWords.figure(score)).font(.system(size: 30, weight: .semibold, design: .rounded)).foregroundStyle(Siris.ink)
                Text(word).font(.caption2).foregroundStyle(tint)
            }
        }
        .frame(width: 104, height: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Readiness \(HealthWords.figure(score)) out of 100, \(word)")
    }
}

private struct HealthLine: View {
    let points: [Double]
    let range: ClosedRange<Double>?
    let label: String
    var height: CGFloat = 60

    var body: some View {
        if points.count > 1 {
            let low = points.min() ?? 0, high = points.max() ?? 1
            let pad = max((high - low) * 0.15, 0.5)
            Chart(Array(points.enumerated()), id: \.offset) { i, value in
                LineMark(x: .value("Time", i), y: .value(label, value))
                    .foregroundStyle(Siris.accent)
                    .interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: range ?? ((low - pad)...(high + pad)))
            .frame(height: height)
            .accessibilityLabel(label)
        }
    }
}
