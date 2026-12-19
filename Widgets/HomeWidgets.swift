import SwiftUI
import WidgetKit
import SirisKit

// 0.18.0: SirisOS on the Home Screen and the Lock Screen, from the server's glance (SirisOS 12.49). The widgets sign
// in as this iPhone with the device key the app shares with them (a Keychain group), so there's nothing to set up.
// They refresh about every half hour, and whenever the app goes to the background. A tap opens that page in the app.

struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: Glance?
    /// Why there's nothing to show ("Open SirisOS and pair it").
    let problem: String?
    /// Shown from the last good glance, because SirisOS couldn't be reached.
    let stale: Bool

    static let sample = GlanceEntry(date: Date(), glance: Glance(
        tasks: .init(count: 3, next: "Book the car service"),
        event: .init(title: "Design review", start: ISO8601DateFormatter().string(from: Date().addingTimeInterval(5400))),
        readiness: .init(score: 78, band: "good"),
        gym: .init(next: "Push", trainedToday: false),
        habits: .init(done: 2, of: 5, left: ["Stretch", "Read", "Walk"]),
        renewal: nil,
        goals: [
            .init(id: "m", title: "Meditate 5 days a week", value: 4.6, target: 5, unit: "days a week", percent: 92, state: "behind", per: "week", todayLogged: 0),
            .init(id: "b", title: "Read 12 books", value: 9, target: 12, unit: "books", percent: 75, state: "on_track"),
            .init(id: "r", title: "Run 1,000 km", value: 640, target: 1000, unit: "km", percent: 64, state: "on_track"),
        ]), problem: nil, stale: false)
}

enum GlanceLoader {
    private static let cacheKey = "glance.last"

    static func entry() async -> GlanceEntry {
        let store = KeychainCredentialStore()
        guard store.load() != nil else {
            return GlanceEntry(date: Date(), glance: nil, problem: "Open SirisOS and pair it.", stale: false)
        }
        do {
            let glance = try await APIClient(store: store).glance()
            if let data = try? JSONEncoder().encode(glance) { UserDefaults.standard.set(data, forKey: cacheKey) }
            return GlanceEntry(date: Date(), glance: glance, problem: nil, stale: false)
        } catch APIError.unpaired {
            return GlanceEntry(date: Date(), glance: nil, problem: "Pair SirisOS again in the app.", stale: false)
        } catch APIError.server(404, _) {
            return GlanceEntry(date: Date(), glance: nil, problem: "Update SirisOS to 12.49 for widgets.", stale: false)
        } catch {
            if let data = UserDefaults.standard.data(forKey: cacheKey), let last = try? JSONDecoder().decode(Glance.self, from: data) {
                return GlanceEntry(date: Date(), glance: last, problem: nil, stale: true)
            }
            return GlanceEntry(date: Date(), glance: nil, problem: "Can't reach SirisOS.", stale: false)
        }
    }
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        if context.isPreview {
            completion(.sample)
            return
        }
        Task { completion(await GlanceLoader.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        Task {
            let entry = await GlanceLoader.entry()
            let next = Date().addingTimeInterval(entry.problem == nil && !entry.stale ? 30 * 60 : 15 * 60)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }
}

// MARK: - Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSToday", provider: GlanceProvider()) { entry in
            TodayView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Your next event, tasks, habits, readiness and the next workout.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    var body: some View {
        content
            .widgetURL(AppLink.url(family == .accessoryCircular ? "/" : "/week"))
            .containerBackground(for: .widget) { WidgetBackdrop(family: family) }
    }

    @ViewBuilder private var content: some View {
        if let glance = entry.glance {
            switch family {
            case .accessoryInline: Text(inline(glance))
            case .accessoryCircular: HabitsGauge(habits: glance.habits)
            case .accessoryRectangular: TodayLockScreen(glance: glance)
            case .systemSmall: TodaySmall(glance: glance, stale: entry.stale)
            case .systemLarge: TodayLarge(glance: glance, stale: entry.stale)
            default: TodayMedium(glance: glance, stale: entry.stale)
            }
        } else {
            Problem(text: entry.problem ?? "Can't reach SirisOS.", family: family)
        }
    }

    private func inline(_ g: Glance) -> String {
        if let start = g.eventStart, let title = g.event?.title {
            return "\(start.formatted(date: .omitted, time: .shortened)) \(title)"
        }
        return g.tasksLine ?? "SirisOS"
    }
}

struct TodaySmall: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Heading(text: "Today", symbol: "sun.max", stale: stale)
            NextEvent(glance: glance, lines: 3)
            Spacer(minLength: 0)
            Footer(parts: [glance.tasksLine, glance.habitsLine])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TodayMedium: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Heading(text: "Today", symbol: "sun.max", stale: stale)
                Link(destination: AppLink.url("/week")) { NextEvent(glance: glance, lines: 2) }
                Spacer(minLength: 0)
                Link(destination: AppLink.url("/tasks")) { NextTask(glance: glance) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Facts(glance: glance)
                .frame(width: 118, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct TodayLarge: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TodayMedium(glance: glance, stale: stale)
                .frame(height: 128)
            Rectangle().fill(Siris.hairline).frame(height: 1)
            if let goals = glance.goals, !goals.isEmpty {
                Link(destination: AppLink.url("/year")) { GoalBars(goals: Array(goals.prefix(3))) }
            } else if let left = glance.habits?.left, !left.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Habits still to do").font(.caption2).foregroundStyle(Siris.ink3)
                    ForEach(left, id: \.self) { Text($0).font(.footnote).foregroundStyle(Siris.ink2) }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct TodayLockScreen: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let start = glance.eventStart, let title = glance.event?.title {
                Text(start, style: .time).font(.caption2.weight(.semibold))
                Text(title).font(.headline).lineLimit(1)
            } else {
                Text("Nothing else on").font(.headline).lineLimit(1)
            }
            Text([glance.tasksLine, glance.habitsLine].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HabitsGauge: View {
    let habits: Glance.Habits?

    var body: some View {
        if let habits, habits.of > 0 {
            Gauge(value: Double(habits.done), in: 0...Double(habits.of)) {
                Image(systemName: "checkmark")
            } currentValueLabel: {
                Text("\(habits.done)/\(habits.of)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "checkmark.circle")
            }
        }
    }
}

// MARK: - Goals

struct GoalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSGoals", provider: GlanceProvider()) { entry in
            GoalsView(entry: entry)
        }
        .configurationDisplayName("Goals")
        .description("This year's goals, the ones that need a push first.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct GoalsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    var body: some View {
        content
            .widgetURL(AppLink.url("/year"))
            .containerBackground(for: .widget) { WidgetBackdrop(family: family) }
    }

    @ViewBuilder private var content: some View {
        if let glance = entry.glance {
            let goals = glance.goals ?? []
            if goals.isEmpty {
                Problem(text: "No goals with a target this year.", family: family)
            } else {
                switch family {
                case .accessoryCircular: GoalGauge(goal: goals[0])
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(goals.prefix(2)) { g in
                            Text(g.title).font(.caption.weight(.semibold)).lineLimit(1)
                            Text(g.figure).font(.caption2).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .systemSmall: GoalRing(goal: goals[0], stale: entry.stale)
                default:
                    VStack(alignment: .leading, spacing: 6) {
                        Heading(text: "Goals", symbol: "target", stale: entry.stale)
                        GoalBars(goals: Array(goals.prefix(3)))
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        } else {
            Problem(text: entry.problem ?? "Can't reach SirisOS.", family: family)
        }
    }
}

struct GoalRing: View {
    let goal: Glance.Goal
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading(text: "Goals", symbol: "target", stale: stale)
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(Siris.hairline, lineWidth: 6)
                    Circle().trim(from: 0, to: goal.fraction)
                        .stroke(goal.tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(goal.percent.rounded()))%").font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink)
                }
                .frame(width: 48, height: 48)
                Spacer(minLength: 0)
            }
            Text(goal.title).font(.footnote.weight(.semibold)).foregroundStyle(Siris.ink).lineLimit(2)
            Text(goal.figure).font(.caption2).foregroundStyle(goal.isBehind ? Siris.warning : Siris.ink2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct GoalGauge: View {
    let goal: Glance.Goal

    var body: some View {
        Gauge(value: goal.fraction) {
            Image(systemName: "target")
        } currentValueLabel: {
            Text(Glance.number(goal.value ?? 0))
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

struct GoalBars: View {
    let goals: [Glance.Goal]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(goals) { g in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(g.title).font(.caption.weight(.semibold)).foregroundStyle(Siris.ink).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(g.figure).font(.caption2).foregroundStyle(g.isBehind ? Siris.warning : Siris.ink2).lineLimit(1)
                    }
                    ProgressView(value: g.fraction).tint(g.tint)
                }
            }
        }
    }
}

extension Glance.Goal {
    var tint: Color { isBehind ? Siris.warning : Siris.mint }
}

// MARK: - Pieces

struct Heading: View {
    let text: String
    let symbol: String
    let stale: Bool

    var body: some View {
        HStack(spacing: 4) {
            Label(text, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(Siris.accent)
            if stale {
                Image(systemName: "icloud.slash").font(.caption2).foregroundStyle(Siris.ink3)
                    .accessibilityLabel("Not up to date: SirisOS couldn't be reached")
            }
        }
    }
}

struct NextEvent: View {
    let glance: Glance
    let lines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let start = glance.eventStart, let title = glance.event?.title {
                Text(start, style: .time).font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink2)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Siris.ink).lineLimit(lines)
            } else {
                Text("Nothing else on today").font(.subheadline).foregroundStyle(Siris.ink2).lineLimit(2)
            }
        }
    }
}

struct NextTask: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let line = glance.tasksLine {
                Text(line).font(.caption2.weight(.semibold)).foregroundStyle(Siris.ink3)
            }
            if let next = glance.tasks?.next {
                Text(next).font(.footnote).foregroundStyle(Siris.ink2).lineLimit(1)
            }
        }
    }
}

struct Facts: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let line = glance.readinessLine { Fact(symbol: "bolt.heart", text: line, path: "/health") }
            if let line = glance.habitsLine { Fact(symbol: "checkmark.circle", text: line, path: "/") }
            if let line = glance.gymLine { Fact(symbol: "dumbbell", text: line, path: "/gym") }
            if let line = glance.renewalLine { Fact(symbol: "calendar.badge.exclamationmark", text: line, path: "/life") }
        }
    }
}

struct Fact: View {
    let symbol: String
    let text: String
    let path: String

    var body: some View {
        Link(destination: AppLink.url(path)) {
            Label {
                Text(text).lineLimit(1).minimumScaleFactor(0.8)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Siris.accent)
            }
            .font(.caption)
            .foregroundStyle(Siris.ink2)
        }
    }
}

struct Footer: View {
    let parts: [String?]

    var body: some View {
        Text(parts.compactMap { $0 }.joined(separator: " · "))
            .font(.caption2).foregroundStyle(Siris.ink2).lineLimit(1).minimumScaleFactor(0.8)
    }
}

struct Problem: View {
    let text: String
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline: Text(text)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "exclamationmark.icloud")
            }
        case .accessoryRectangular: Text(text).font(.caption).lineLimit(2)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Label("SirisOS", systemImage: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(Siris.accent)
                Text(text).font(.footnote).foregroundStyle(Siris.ink2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// SirisOS's wallpaper behind a Home Screen widget; nothing behind a Lock Screen one (the system draws it).
struct WidgetBackdrop: View {
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: Color.clear
        default: Siris.wallpaper
        }
    }
}
