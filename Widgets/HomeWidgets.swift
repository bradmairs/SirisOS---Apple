import SwiftUI
import WidgetKit
import SirisKit

// 0.18.0: SirisOS on the Home Screen and the Lock Screen, from the server's glance (SirisOS 12.49). The widgets sign
// in as this iPhone with the device key the app shares with them (a Keychain group), so there's nothing to set up.
// They refresh about every half hour, and whenever the app goes to the background. A tap opens that page in the app.

struct GlanceEntry: TimelineEntry {
    /// A made-up week for the widget gallery.
    static func sampleDays() -> [Glance.Day] {
        let sleep: [Double] = [6.9, 8.1, 7.2, 6.4, 7.6, 7.4, 0]
        let steps: [Double] = [8200, 11900, 6400, 9100, 10400, 7300, 4200]
        var out: [Glance.Day] = []
        for i in 0..<7 {
            let date = ISO8601DateFormatter.day(Date().addingTimeInterval(Double(i - 6) * 86400))
            out.append(Glance.Day(date: date, steps: steps[i], sleepHours: sleep[i] > 0 ? sleep[i] : nil,
                                  exerciseMinutes: i == 6 ? 18 : 35, mindfulMinutes: i == 6 ? 6 : 10))
        }
        return out
    }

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
        ],
        days: GlanceEntry.sampleDays(),
        agenda: [
            .init(title: "Design review", start: ISO8601DateFormatter().string(from: Date().addingTimeInterval(5400)), location: "Room 2"),
            .init(title: "Site visit", start: ISO8601DateFormatter().string(from: Date().addingTimeInterval(12600))),
            .init(title: "SETSTRA: Push", start: ISO8601DateFormatter().string(from: Date().addingTimeInterval(25200))),
        ],
        habitList: [.init(name: "Meditate", done: true, streak: 12), .init(name: "Stretch", done: true, streak: 4),
                    .init(name: "Read", done: false), .init(name: "No phone in bed", done: false, streak: 2)],
        gymWeek: .init(days: [true, false, true, false, false, false, false], today: 3, perWeek: 4),
        sleepGoal: 8,
        taskList: [
            .init(id: "1", title: "Book the car service", due: Glance.day(Date().addingTimeInterval(-86_400)), group: "overdue"),
            .init(id: "2", title: "Send the drawings", due: Glance.day(Date()), time: "14:00"),
            .init(id: "3", title: "Pick up the parcel", due: Glance.day(Date())),
            .init(id: "4", title: "Call the plumber", due: Glance.day(Date().addingTimeInterval(86_400)), group: "week"),
            .init(id: "5", title: "Print the tickets", due: Glance.day(Date().addingTimeInterval(2 * 86_400)), group: "week"),
        ],
        energy: .init(now: 62, start: 84, band: "Steady", summary: "Enough for your planned workout.",
                      timeline: [84, 82, 80, 77, 75, 70, 68, 65, 62].enumerated().map { .init(time: String(format: "%02d:00", 7 + $0.offset), value: $0.element) }),
        plants: .init(of: 5, due: [.init(id: "f", name: "Fern", late: 1), .init(id: "b", name: "Basil")], next: .init(name: "Monstera", days: 3)),
        bins: .init(date: Glance.day(Date().addingTimeInterval(86_400)), kinds: ["rubbish", "recycling"], text: "Rubbish and recycling")),
        problem: nil, stale: false)
}

extension ISO8601DateFormatter {
    /// "2026-12-19", for the sample's week.
    static func day(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        f.timeZone = .current
        return f.string(from: date)
    }
}

enum GlanceLoader {
    fileprivate static let cacheKey = "glance.last"

    static func entry() async -> GlanceEntry {
        let store = KeychainCredentialStore()
        guard store.load() != nil else {
            return GlanceEntry(date: Date(), glance: nil, problem: "Open SirisOS and pair it.", stale: false)
        }
        do {
            let glance = try await APIClient(store: store).glance()
            keep(glance)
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

extension GlanceLoader {
    fileprivate static func keep(_ glance: Glance) {
        if let data = try? JSONEncoder().encode(glance) { UserDefaults.standard.set(data, forKey: cacheKey) }
    }

    /// 0.25.0: a tap SirisOS has taken, in the kept glance too, so it still shows if the read after it doesn't get through.
    static func change(_ edit: (Glance) -> Glance) {
        guard let data = UserDefaults.standard.data(forKey: cacheKey), let last = try? JSONDecoder().decode(Glance.self, from: data) else { return }
        keep(edit(last))
    }
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        Look.refresh()
        if context.isPreview {
            completion(.sample)
            return
        }
        Task { completion(await GlanceLoader.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        Look.refresh()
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


// 0.18.1: in SirisOS's own look, from the web app's glass.css: black under pools of deep blue light, glass panels with
// a cyan rim, cyan for what's next, mint for done and on track, amber for behind, and rings and bars that glow.

struct TodaySmall: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: "Next up", stale: stale)
            Spacer(minLength: 4)
            EventHero(glance: glance, timeSize: 30, titleLines: 2)
            Spacer(minLength: 6)
            HStack(spacing: 6) {
                HabitDots(habits: glance.habits, size: 7)
                Spacer(minLength: 0)
                if let tasks = glance.tasks { Chip(symbol: "checklist", text: "\(tasks.count)") }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TodayMedium: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        HStack(spacing: 12) {
            Link(destination: AppLink.url("/week")) {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Next up", stale: stale)
                    Spacer(minLength: 4)
                    EventHero(glance: glance, timeSize: 28, titleLines: 1)
                    Spacer(minLength: 6)
                    NextTask(glance: glance)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            VStack(spacing: 8) {
                Link(destination: AppLink.url("/health")) { ReadinessRing(readiness: glance.readiness) }
                Link(destination: AppLink.url("/")) { HabitDots(habits: glance.habits, size: 7) }
                if let gym = glance.gymLine {
                    Link(destination: AppLink.url("/gym")) { Chip(symbol: "dumbbell.fill", text: gym.replacingOccurrences(of: "Gym: ", with: "")) }
                }
            }
            .frame(width: 104)
            .padding(.vertical, 8)
            .glassPanel()
        }
    }
}

struct TodayLarge: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TodayMedium(glance: glance, stale: stale)
                .frame(height: 140)
            if let goals = glance.goals, !goals.isEmpty {
                Link(destination: AppLink.url("/year")) {
                    VStack(alignment: .leading, spacing: 9) {
                        Eyebrow(text: "Goals", stale: false)
                        GoalBars(goals: Array(goals.prefix(3)))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
                }
            }
            if let renewal = glance.renewalLine {
                Link(destination: AppLink.url("/life")) { Chip(symbol: "calendar.badge.exclamationmark", text: renewal, tint: Look.warning) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The next event, big: its time, how long until it, and what it is.
struct EventHero: View {
    let glance: Glance
    let timeSize: CGFloat
    let titleLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let start = glance.eventStart, let title = glance.event?.title {
                Text(start, style: .time)
                    .font(Look.figure(timeSize))
                    .foregroundStyle(LinearGradient(colors: [Look.ink, Look.bold ? Look.ink : Look.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .glow(color: Look.accent.opacity(0.45), radius: 8)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(titleLines)
                if start > Date() {
                    (Text("in ") + Text(start, style: .relative))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Look.accent).lineLimit(1)
                }
            } else {
                Image(systemName: "sparkles").font(.system(size: timeSize * 0.7, weight: .semibold)).foregroundStyle(Look.mint)
                    .glow(color: Look.mint.opacity(0.5), radius: 8)
                Text("Clear for the rest of today").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(2)
            }
        }
    }
}

struct NextTask: View {
    let glance: Glance

    var body: some View {
        if let tasks = glance.tasks {
            HStack(spacing: 6) {
                ZStack {
                    Circle().fill(Look.accent.opacity(0.16))
                    Text("\(tasks.count)").font(Look.figure(11)).foregroundStyle(Look.accent)
                }
                .frame(width: 20, height: 20)
                Text(tasks.next ?? "No tasks left today").font(.system(size: 12)).foregroundStyle(Look.ink2).lineLimit(1)
            }
        }
    }
}

/// Readiness as a glowing ring, cyan into mint, amber when it's low.
struct ReadinessRing: View {
    let readiness: Glance.Readiness?

    var body: some View {
        let score = readiness?.score
        let low = (score ?? 100) < 50
        ZStack {
            GlowRing(fraction: (score ?? 0) / 100, colors: low ? [Look.warning.opacity(0.6), Look.warning] : [Look.accentStrong, Look.accent, Look.mint],
                     lineWidth: 6)
            VStack(spacing: 0) {
                Text(score.map { String(Int($0.rounded())) } ?? "–")
                    .font(Look.figure(20)).foregroundStyle(Look.ink)
                Text("READY").font(.system(size: 7, weight: .bold)).tracking(1).foregroundStyle(Look.ink3)
            }
        }
        .frame(width: 62, height: 62)
    }
}

/// Today's habits as dots: mint and glowing when done.
struct HabitDots: View {
    let habits: Glance.Habits?
    let size: CGFloat

    var body: some View {
        if let habits, habits.of > 0 {
            HStack(spacing: size * 0.6) {
                ForEach(0..<min(habits.of, 7), id: \.self) { i in
                    Look.dot
                        .fill(i < habits.done ? Look.mint : Look.hairline)
                        .overlay(Look.dot.stroke(i < habits.done ? Color.clear : Look.rimHigh.opacity(0.5), lineWidth: 0.5))
                        .glow(color: i < habits.done ? Look.mint.opacity(0.7) : .clear, radius: 3)
                        .frame(width: size, height: size)
                }
            }
            .accessibilityLabel("Habits \(habits.done) of \(habits.of)")
        }
    }
}

// MARK: - Lock Screen

struct TodayLockScreen: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let start = glance.eventStart, let title = glance.event?.title {
                Text(start, style: .time).font(.caption2.weight(.semibold))
                Text(title).font(.headline).lineLimit(1).widgetAccentable()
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
                            Text(g.title).font(.caption.weight(.semibold)).lineLimit(1).widgetAccentable()
                            Text(g.figure).font(.caption2).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .systemSmall: GoalHero(goal: goals[0], stale: entry.stale)
                default:
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Goals \(Calendar.current.component(.year, from: Date()))", stale: entry.stale)
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(goals.prefix(3)) { GoalTile(goal: $0) }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        } else {
            Problem(text: entry.problem ?? "Can't reach SirisOS.", family: family)
        }
    }
}

/// The goal that most needs a push, as a big glowing ring.
struct GoalHero: View {
    let goal: Glance.Goal
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: goal.isBehind ? "Needs a push" : "On track", stale: stale, tint: goal.tint)
            ZStack {
                GlowRing(fraction: goal.fraction, colors: goal.ringColors, lineWidth: 8)
                VStack(spacing: -1) {
                    Text(Glance.number(goal.value ?? 0)).font(Look.figure(22)).foregroundStyle(Look.ink)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text("of \(Glance.number(goal.target ?? 0))").font(.system(size: 10, weight: .semibold)).foregroundStyle(Look.ink3)
                }
                .padding(.horizontal, 10)
            }
            .frame(width: 76, height: 76)
            .frame(maxWidth: .infinity)
            Text(goal.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One of three goals side by side: a ring with its percentage, its name and how far along it is.
struct GoalTile: View {
    let goal: Glance.Goal

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                GlowRing(fraction: goal.fraction, colors: goal.ringColors, lineWidth: 5)
                Text("\(Int(goal.percent.rounded()))%").font(Look.figure(13)).foregroundStyle(Look.ink)
            }
            .frame(width: 50, height: 50)
            Text(goal.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(2)
                .multilineTextAlignment(.center)
            Text(goal.shortFigure).font(.system(size: 9)).foregroundStyle(goal.isBehind ? Look.warning : Look.ink2).lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .glassPanel()
    }
}

struct GoalBars: View {
    let goals: [Glance.Goal]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(goals) { g in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(g.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(g.figure).font(.system(size: 11, weight: .medium)).foregroundStyle(g.isBehind ? Look.warning : Look.ink2).lineLimit(1)
                    }
                    GlowBar(fraction: g.fraction, colors: g.ringColors)
                }
            }
        }
    }
}

extension Glance.Goal {
    var tint: Color { isBehind ? Look.warning : Look.mint }
    /// "4.6 of 5/wk", "9 of 12 books": for a narrow tile.
    var shortFigure: String {
        guard let target else { return Glance.number(value ?? 0) }
        let base = "\(Glance.number(value ?? 0)) of \(Glance.number(target))"
        switch per {
        case "week": return base + "/wk"
        case "month": return base + "/mo"
        default: return unit.isEmpty ? base : "\(base) \(unit)"
        }
    }
    var ringColors: [Color] { isBehind ? [Look.warning.opacity(0.55), Look.warning] : [Look.accentStrong, Look.accent, Look.mint] }
}

// MARK: - Pieces

/// SirisOS's small caps label over a section, with a cloud when it's showing the last glance it got.
struct Eyebrow: View {
    let text: String
    let stale: Bool
    var tint: Color = Look.accent

    var body: some View {
        HStack(spacing: 5) {
            if Look.bold {
                Slant(lean: 0.4).fill(tint == Look.warning || tint == Look.critical ? tint : Look.accent).frame(width: 9, height: 9)
            } else {
                Circle().fill(tint).frame(width: 5, height: 5).glow(color: tint, radius: 3)
            }
            Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(Look.bold ? Look.ink : tint).lineLimit(1)
            if stale {
                Image(systemName: "icloud.slash").font(.system(size: 9, weight: .semibold)).foregroundStyle(Look.ink3)
                    .accessibilityLabel("Not up to date: SirisOS couldn't be reached")
            }
        }
    }
}

/// A glass pill with a symbol: "✓ 3", "Push".
struct Chip: View {
    let symbol: String
    let text: String
    var tint: Color = Look.accent

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(tint)
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Look.pill.fill(Look.glassFill))
        .overlay(Look.pill.stroke(LinearGradient(colors: [Look.rimHigh, Look.rimLow], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
    }
}

/// A ring that fills along a gradient and glows in its last colour.
struct GlowRing: View {
    let fraction: Double
    let colors: [Color]
    let lineWidth: CGFloat

    var body: some View {
        let f = min(max(fraction, 0), 1)
        ZStack {
            Circle().stroke(Look.hairline, lineWidth: lineWidth)
            if Look.bold { cut(f) } else { glowing(f) }
        }
        .padding(lineWidth / 2)
    }

    /// Bold black: one flat colour with square ends, and a white one's tip lit.
    @ViewBuilder private func cut(_ f: Double) -> some View {
        let colour = colors.last ?? Look.accent
        if f > 0 {
            Circle().trim(from: 0, to: f).stroke(colour, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)).rotationEffect(.degrees(-90))
            if colour == Look.ink {
                Circle().trim(from: max(0, f - 0.07), to: f).stroke(Look.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
        }
    }

    private func glowing(_ f: Double) -> some View {
            Circle()
                .trim(from: 0, to: max(f, 0.001))
                .stroke(AngularGradient(colors: colors, center: .center, startAngle: .degrees(0), endAngle: .degrees(max(f, 0.01) * 360)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .glow(color: (colors.last ?? Look.accent).opacity(0.6), radius: lineWidth)
    }
}

/// A capsule bar that fills along a gradient and glows.
struct GlowBar: View {
    let fraction: Double
    let colors: [Color]

    var body: some View {
        if Look.bold {
            BoldBar(fraction: fraction, pieces: 24, height: 6, tint: colors.last == Look.warning ? Look.warning : Look.accent)
        } else {
            glowing
        }
    }

    private var glowing: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Look.hairline)
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(geo.size.width * min(max(fraction, 0), 1), 5))
                    .glow(color: (colors.last ?? Look.accent).opacity(0.6), radius: 4)
            }
        }
        .frame(height: 5)
    }
}

extension View {
    /// SirisOS's glass: a dark see-through panel with a cyan rim, lit from the top.
    func glassPanel(radius glass: CGFloat = 18) -> some View {
        let radius = Look.bold ? 3 : glass
        return background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Look.glassFill)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [Look.accent.opacity(Look.bold ? 0 : 0.08), .clear], startPoint: .top, endPoint: .center))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(LinearGradient(colors: [Look.rimHigh, Look.rimLow], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                )
        )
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
                Eyebrow(text: "SirisOS", stale: false)
                Text(text).font(.footnote).foregroundStyle(Look.ink2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// SirisOS's wallpaper behind a Home Screen widget; nothing behind a Lock Screen one (the system draws it).

/// SirisOS's wallpaper behind a Home Screen widget (black under pools of blue light, as in the web app); nothing behind
/// a Lock Screen one (the system draws it).
struct WidgetBackdrop: View {
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: Color.clear
        default:
            if Look.bold { Color.black } else { glass }
        }
    }

    private var glass: some View {
            ZStack {
                Color.black
                RadialGradient(colors: [Siris.wall2.opacity(0.6), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
                RadialGradient(colors: [Siris.wall4.opacity(0.55), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 280)
                RadialGradient(colors: [Siris.wall1.opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: 300)
                LinearGradient(colors: [.clear, Siris.wall3.opacity(0.7)], startPoint: .top, endPoint: .bottom)
            }
    }
}
