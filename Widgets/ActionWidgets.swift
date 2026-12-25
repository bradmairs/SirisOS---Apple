import AppIntents
import SwiftUI
import WidgetKit
import SirisKit

// 0.25.0: six more, in the same look: Tasks, How rested, Energy, Plants, Bin night and Quick actions. The first four read
// what SirisOS adds to the glance from SirisOS 12.87. Tasks, Plants and How rested can be answered in the widget: the tap runs
// here, signed in as this iPhone, and iOS reads the widgets again after it.

private let needsUpdate = "Update SirisOS on the server for this widget."

// MARK: - Taps

struct TickTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Finish a task"
    static let isDiscoverable = false

    @Parameter(title: "Task") var id: String

    init() {}
    init(id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        _ = try await APIClient(store: KeychainCredentialStore()).changeTasks([id], .done)
        GlanceLoader.change { $0.ticked(id) }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct WaterPlantsIntent: AppIntent {
    static let title: LocalizedStringResource = "Plants watered"
    static let isDiscoverable = false

    @Parameter(title: "Plants") var ids: [String]

    init() {}
    init(ids: [String]) { self.ids = ids }

    func perform() async throws -> some IntentResult {
        try await APIClient(store: KeychainCredentialStore()).waterPlants(ids)
        GlanceLoader.change { $0.watered(ids) }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct RateRestIntent: AppIntent {
    static let title: LocalizedStringResource = "How rested"
    static let isDiscoverable = false

    @Parameter(title: "Rating") var rating: Int
    /// The morning it was asked, so a tap just after midnight isn't the next day's.
    @Parameter(title: "Day") var day: String

    init() {}
    init(rating: Int, day: String) {
        self.rating = rating
        self.day = day
    }

    func perform() async throws -> some IntentResult {
        try await APIClient(store: KeychainCredentialStore()).rateRest(rating, day: day)
        GlanceLoader.change { $0.rated(rating, on: day) }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Tasks

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSTasks", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/tasks") { g, family in
                switch family {
                case .accessoryRectangular: TasksLockScreen(glance: g, date: entry.date)
                case .systemSmall: TasksList(glance: g, entry: entry, rows: 3, roomy: false)
                case .systemLarge: TasksList(glance: g, entry: entry, rows: 7, roomy: true)
                default: TasksList(glance: g, entry: entry, rows: 3, roomy: true)
                }
            }
        }
        .configurationDisplayName("Tasks")
        .description("What's due, ticked off without opening the app.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct TasksList: View {
    let glance: Glance
    let entry: GlanceEntry
    let rows: Int
    /// A glass row with when it's due; the small one has just the circle and the name.
    let roomy: Bool

    var body: some View {
        let all = glance.taskList ?? []
        let today = Glance.day(entry.date)
        VStack(alignment: .leading, spacing: roomy ? 6 : 8) {
            HStack {
                Eyebrow(text: "Tasks", stale: entry.stale)
                Spacer(minLength: 4)
                if let n = glance.tasks?.count, n > 0 {
                    Text(roomy ? "\(n) due" : "\(n)").font(Look.figure(11)).foregroundStyle(Look.ink2)
                }
            }
            if glance.taskList == nil {
                Text(needsUpdate).font(.system(size: 12)).foregroundStyle(Look.ink2)
            } else if all.isEmpty {
                AllClear(text: "Nothing due this week")
            } else {
                ForEach(all.prefix(rows)) { t in TaskLine(task: t, today: today, roomy: roomy) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TaskLine: View {
    let task: Glance.TaskRow
    let today: String
    let roomy: Bool

    var body: some View {
        let late = task.isLate(today: today)
        HStack(spacing: 8) {
            Button(intent: TickTaskIntent(id: task.id)) {
                (Look.bold ? AnyShape(Rectangle()) : AnyShape(Circle()))
                    .stroke(late ? Look.warning : Look.accent, lineWidth: 1.6)
                    .glow(color: (late ? Look.warning : Look.accent).opacity(0.7), radius: 3)
                    .frame(width: 17, height: 17)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Finish \(task.title)")
            Text(task.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(roomy ? 1 : 2)
            Spacer(minLength: 0)
            if roomy, let when = task.when(today: today) {
                Text(when).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(late ? Look.warning : Look.ink3).lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, roomy ? 6 : 0)
        .padding(.trailing, roomy ? 4 : 0)
        .padding(.vertical, roomy ? 3 : 0)
        .background { if roomy { Color.clear.glassPanel(radius: 11) } }
        .overlay(alignment: .leading) { if roomy, Look.bold { Rectangle().fill(late ? Look.warning : Look.ink).frame(width: 3) } }
    }
}

struct AllClear: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 24, weight: .semibold)).foregroundStyle(Look.mint)
                .glow(color: Look.mint.opacity(0.6), radius: 8)
            Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(2)
        }
        .frame(maxHeight: .infinity)
    }
}

struct TasksLockScreen: View {
    let glance: Glance
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(glance.tasksLine ?? "Tasks").font(.headline).widgetAccentable()
            ForEach((glance.taskList ?? []).prefix(2)) { t in Text(t.title).font(.caption).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - How rested

struct RestedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSRested", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/health") { g, family in
                RestedView(glance: g, entry: entry, wide: family != .systemSmall)
            }
        }
        .configurationDisplayName("How rested")
        .description("Say how rested you feel each morning, and see the week.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RestedView: View {
    let glance: Glance
    let entry: GlanceEntry
    let wide: Bool

    private var day: String { Glance.day(entry.date) }

    var body: some View {
        if wide {
            HStack(spacing: 14) {
                question.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    Text("THIS WEEK").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(Look.ink3)
                    BarChart(days: glance.days ?? [], value: \.rested, goal: 4, colors: [Look.brain, Look.accent], top: 5)
                }
                .padding(10)
                .frame(width: 142)
                .glassPanel()
            }
        } else {
            question
        }
    }

    @ViewBuilder private var question: some View {
        let given = glance.rested(on: day)
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "How rested", stale: entry.stale, tint: Look.brain)
            Spacer(minLength: 0)
            if let given, (1...5).contains(given) {
                Text(Glance.restedWords[given - 1])
                    .font(Look.figure(26))
                    .foregroundStyle(LinearGradient(colors: [Look.ink, Look.bold ? Look.ink : Look.brain], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .minimumScaleFactor(0.7).lineLimit(1)
            } else {
                Text("How rested do you feel?").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(2)
            }
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { n in
                    Button(intent: RateRestIntent(rating: n, day: day)) {
                        ZStack {
                            Look.dot.fill(n <= (given ?? 0) ? (Look.bold ? (n == given ? Look.accent : Look.ink) : Look.brain) : Look.glassFill)
                                .overlay(Look.dot.stroke(n <= (given ?? 0) ? Color.clear : Look.rimHigh, lineWidth: 1))
                                .glow(color: n <= (given ?? 0) ? Look.brain.opacity(0.7) : .clear, radius: 4)
                            Text("\(n)").font(Look.figure(11))
                                .foregroundStyle(n <= (given ?? 0) ? Look.accentInk : Look.ink2)
                        }
                        .frame(maxWidth: 26, maxHeight: 26)
                        .aspectRatio(1, contentMode: .fit)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Glance.restedWords[n - 1])
                }
            }
            HStack {
                Text("Exhausted")
                Spacer(minLength: 2)
                Text("Great")
            }
            .font(.system(size: 9, weight: .semibold)).foregroundStyle(Look.ink3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Energy

struct EnergyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSEnergy", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/health") { g, family in
                // Only today's: after midnight, what's kept says nothing about the new day.
                let energy = g.isFrom(Glance.day(entry.date)) ? g.energy : nil
                switch family {
                case .accessoryCircular: EnergyGauge(energy: energy)
                case .systemSmall: EnergySmall(energy: energy, stale: entry.stale)
                default: EnergyMedium(energy: energy, readiness: g.readiness, stale: entry.stale)
                }
            }
        }
        .configurationDisplayName("Energy")
        .description("What's left in the tank today, and how it's gone.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

extension Glance.Energy {
    var colors: [Color] {
        switch level {
        case .charged: return [Look.accentStrong, Look.accent, Look.mint]
        case .steady: return [Look.accentStrong, Look.accent]
        case .low: return [Look.warning.opacity(0.55), Look.warning]
        case .drained: return [Look.critical.opacity(0.55), Look.critical]
        }
    }
    var tint: Color { colors.last ?? Look.accent }
}

struct EnergySmall: View {
    let energy: Glance.Energy?
    let stale: Bool

    var body: some View {
        if Look.bold { big } else { ring }
    }

    /// Bold black: the figure, as big as it goes, and a bar under it.
    private var big: some View {
        let low = energy?.level == .low || energy?.level == .drained
        return VStack(alignment: .leading, spacing: 5) {
            Eyebrow(text: "Energy", stale: stale, tint: low ? Look.warning : Look.accent)
            Spacer(minLength: 0)
            Text(energy?.now.map { "\(Int($0.rounded()))" } ?? "–").font(Look.figure(62)).foregroundStyle(Look.ink).lineLimit(1).minimumScaleFactor(0.5)
            Spacer(minLength: 0)
            BoldBar(fraction: (energy?.now ?? 0) / 100, tint: low ? Look.warning : Look.accent)
            Text((energy?.word ?? "Not yet").uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(low ? Look.warning : Look.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var ring: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "Energy", stale: stale, tint: energy?.tint ?? Look.accent)
            ZStack {
                GlowRing(fraction: (energy?.now ?? 0) / 100, colors: energy?.colors ?? [Look.accent], lineWidth: 9)
                VStack(spacing: 0) {
                    Image(systemName: "bolt.fill").font(.system(size: 11)).foregroundStyle(energy?.tint ?? Look.ink3)
                    Text(energy?.now.map { "\(Int($0.rounded()))" } ?? "–")
                        .font(Look.figure(24)).foregroundStyle(Look.ink)
                    Text(energy?.word ?? "Not yet").font(.system(size: 9, weight: .semibold)).foregroundStyle(Look.ink3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct EnergyMedium: View {
    let energy: Glance.Energy?
    let readiness: Glance.Readiness?
    let stale: Bool

    var body: some View {
        HStack(spacing: 14) {
            EnergySmall(energy: energy, stale: stale).frame(width: 118)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("TODAY").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(Look.ink3)
                    Spacer()
                    if let start = energy?.start {
                        Text("woke at \(Int(start.rounded()))").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Look.ink2)
                    }
                }
                if let points = energy?.timeline?.map(\.value), points.count > 1 {
                    GlowLine(values: points, color: energy?.tint ?? Look.accent)
                } else {
                    Spacer(minLength: 0)
                }
                Text(energy?.summary ?? "It shows once last night's sleep is in.").font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Look.ink2).lineLimit(2)
            }
            .padding(10)
            .frame(maxHeight: .infinity)
            .glassPanel()
        }
    }
}

/// A line from 0 to 100 that glows, with its last point lit: how the day's gone.
struct GlowLine: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let step = geo.size.width / CGFloat(max(values.count - 1, 1))
            let points = values.enumerated().map { i, v in
                CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(min(max(v, 0), 100) / 100)))
            }
            let line = Path { p in p.addLines(points) }
            ZStack {
                Path { p in
                    p.addLines(points)
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    p.addLine(to: CGPoint(x: 0, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                line.stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).glow(color: color.opacity(0.7), radius: 4)
                if let last = points.last {
                    Circle().fill(Look.ink).frame(width: 6, height: 6).glow(color: color, radius: 4).position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct EnergyGauge: View {
    let energy: Glance.Energy?

    var body: some View {
        Gauge(value: min(max(energy?.now ?? 0, 0), 100), in: 0...100) {
            Image(systemName: "bolt.fill")
        } currentValueLabel: {
            Text(energy?.now.map { "\(Int($0.rounded()))" } ?? "–")
        }
        .gaugeStyle(.accessoryCircular)
        .accessibilityLabel(energy?.now.map { "Energy \(Int($0.rounded()))" } ?? "Energy not known yet")
    }
}

// MARK: - Plants

struct PlantsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSPlants", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/plants") { g, family in
                PlantsView(plants: g.plants, stale: entry.stale, wide: family != .systemSmall)
            }
        }
        .configurationDisplayName("Plants")
        .description("Which plants need water today, and a tap once they've had it.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PlantsView: View {
    let plants: Glance.Plants?
    let stale: Bool
    let wide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Eyebrow(text: "Plants", stale: stale, tint: Look.mint)
                Spacer(minLength: 4)
                if wide, let plants, !plants.due.isEmpty { Text(plants.line).font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.ink3) }
            }
            if let plants {
                if plants.due.isEmpty {
                    Spacer(minLength: 0)
                    Image(systemName: "leaf.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(Look.mint)
                        .glow(color: Look.mint.opacity(0.6), radius: 8)
                    Text(plants.of == 0 ? "No plants yet" : "All watered").font(Look.figure(15)).foregroundStyle(Look.ink)
                    if plants.of > 0, plants.next != nil {
                        Text("Next: \(plants.line)").font(.system(size: 11, weight: .medium)).foregroundStyle(Look.ink2).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                } else if wide {
                    HStack(spacing: 8) {
                        ForEach(plants.due.prefix(3)) { p in PlantTile(plant: p) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(plants.due.prefix(plants.due.count > 3 ? 2 : 3)) { p in
                            HStack(spacing: 5) {
                                Image(systemName: "drop.fill").font(.system(size: 9)).foregroundStyle(p.late > 0 ? Look.warning : Look.accent)
                                Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(1)
                            }
                        }
                        if plants.due.count > 3 {
                            Text("and \(plants.due.count - 2) more").font(.system(size: 11)).foregroundStyle(Look.ink3)
                        }
                    }
                    Spacer(minLength: 0)
                    WateredButton(ids: plants.due.map(\.id), text: plants.due.count == 1 ? "Watered" : "All watered")
                }
            } else {
                Text(needsUpdate).font(.system(size: 12)).foregroundStyle(Look.ink2)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct PlantTile: View {
    let plant: Glance.Plants.Due

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "leaf.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Look.mint)
                .glow(color: Look.mint.opacity(0.6), radius: 5)
            Text(plant.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(1)
            Text(plant.late > 0 ? "\(plant.late) day\(plant.late == 1 ? "" : "s") late" : "Today")
                .font(.system(size: 9, weight: .medium)).foregroundStyle(plant.late > 0 ? Look.warning : Look.ink3)
            WateredButton(ids: [plant.id], text: "Watered")
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassPanel()
    }
}

struct WateredButton: View {
    let ids: [String]
    let text: String

    var body: some View {
        Button(intent: WaterPlantsIntent(ids: ids)) {
            Label(text, systemImage: "drop.fill")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(Look.accentInk).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.vertical, 6).padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .background(Look.pill.fill(LinearGradient(colors: [Look.accent, Look.accentStrong], startPoint: .top, endPoint: .bottom)))
                .glow(color: Look.accent.opacity(0.5), radius: 5)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bin night

struct BinsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSBins", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/") { g, family in
                BinsView(bins: g.bins, today: Glance.day(entry.date), stale: entry.stale, lockScreen: family == .accessoryRectangular)
            }
        }
        .configurationDisplayName("Bin night")
        .description("Which bins go out next, and when.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

struct BinsView: View {
    let bins: Glance.Bins?
    let today: String
    let stale: Bool
    let lockScreen: Bool

    var body: some View {
        let when = bins?.when(today: today)
        let soon = (bins?.days(today: today) ?? 9) <= 1
        if lockScreen {
            VStack(alignment: .leading, spacing: 1) {
                Label(when ?? "Bins", systemImage: "trash.fill").font(.headline).widgetAccentable()
                Text(when == nil ? "Nothing set" : bins?.text ?? "").font(.caption).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                Eyebrow(text: "Bins", stale: stale, tint: soon ? Look.warning : Look.accent)
                Spacer(minLength: 0)
                if let bins, let when {
                    HStack(spacing: 10) {
                        ForEach(bins.kinds, id: \.self) { kind in
                            Image(systemName: "trash.fill").font(.system(size: bins.kinds.count > 2 ? 22 : 30, weight: .semibold))
                                .foregroundStyle(Self.lid(kind)).glow(color: Self.lid(kind).opacity(0.6), radius: 7)
                        }
                    }
                    .accessibilityHidden(true)
                    Text(when).font(Look.figure(17)).foregroundStyle(soon ? Look.warning : Look.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(bins.text).font(.system(size: 12, weight: .medium)).foregroundStyle(Look.ink2).lineLimit(2)
                } else {
                    Image(systemName: "trash").font(.system(size: 28, weight: .semibold)).foregroundStyle(Look.ink3)
                    Text("Add your bins in SirisOS to see which go out.").font(.system(size: 12)).foregroundStyle(Look.ink2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The lids' usual colours, in either look: red, yellow, green, purple.
    static func lid(_ kind: String) -> Color {
        switch kind {
        case "rubbish": return Siris.critical
        case "recycling": return Siris.warning
        case "green": return Siris.mint
        case "glass": return Siris.brain
        default: return Siris.accent
        }
    }
}

// MARK: - Quick actions

/// Six doors into the app. It shows nothing from the server, so it's always ready, like Fill-up.
struct QuickActionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSActions", provider: FuelProvider()) { _ in QuickActionsView() }
            .configurationDisplayName("Quick actions")
            .description("Talk to Siris, note something down, or log fuel, a trip, a receipt or work.")
            .supportedFamilies([.systemMedium])
    }
}

struct QuickActionsView: View {
    private struct Action: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let tint: Color
    }

    private let actions = [
        Action(id: "/talk", name: "Talk", symbol: "waveform", tint: Look.accent),
        Action(id: "/capture", name: "Note it", symbol: "square.and.pencil", tint: Look.mint),
        Action(id: "/work", name: "Work", symbol: "timer", tint: Look.brain),
        Action(id: AppLink.fillUp, name: "Fill-up", symbol: "fuelpump.fill", tint: Look.warning),
        Action(id: AppLink.trip, name: "Trip", symbol: "car.fill", tint: Look.accent),
        Action(id: AppLink.receipt, name: "Receipt", symbol: "doc.text.viewfinder", tint: Look.mint),
    ]

    var body: some View {
        VStack(spacing: 8) {
            row(actions.prefix(3))
            row(actions.suffix(3))
        }
        .containerBackground(for: .widget) { WidgetBackdrop(family: .systemMedium) }
    }

    private func row(_ some: ArraySlice<Action>) -> some View {
        HStack(spacing: 8) {
            ForEach(some) { a in
                Link(destination: AppLink.url(a.id)) {
                    VStack(spacing: 4) {
                        Image(systemName: a.symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(a.tint)
                            .glow(color: a.tint.opacity(0.6), radius: 5)
                        Text(a.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .glassPanel(radius: 16)
                }
            }
        }
    }
}
