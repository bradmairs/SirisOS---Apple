import SwiftUI
import WidgetKit
import SirisKit

// 0.19.0: five more widgets, from the same glance (SirisOS 12.50), in SirisOS's look: Sleep, Activity, Agenda, Habits
// and SirisGym. Charts are drawn by hand so they glow like the rest of SirisOS.

/// The shared shell: SirisOS's backdrop, a tap that opens `path`, and what to say when there's nothing to show.
struct GlanceWidgetView<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry
    let path: String
    @ViewBuilder let content: (Glance, WidgetFamily) -> Content

    var body: some View {
        Group {
            if let glance = entry.glance {
                content(glance, family)
            } else {
                Problem(text: entry.problem ?? "Can't reach SirisOS.", family: family)
            }
        }
        .widgetURL(AppLink.url(path))
        .containerBackground(for: .widget) { WidgetBackdrop(family: family) }
    }
}

// MARK: - Sleep

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSSleep", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/health") { g, family in
                switch family {
                case .accessoryCircular: SleepGauge(glance: g)
                case .systemSmall: SleepSmall(glance: g, stale: entry.stale)
                default: SleepMedium(glance: g, stale: entry.stale)
                }
            }
        }
        .configurationDisplayName("Sleep")
        .description("Last night against your goal, and the week's nights.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

private let night = [Siris.brain, Siris.accent]

struct SleepSmall: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        let goal = glance.sleepGoal ?? 8
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "Last night", stale: stale, tint: Siris.brain)
            ZStack {
                GlowRing(fraction: (glance.lastNight ?? 0) / goal, colors: night, lineWidth: 9)
                VStack(spacing: 0) {
                    Image(systemName: "moon.stars.fill").font(.system(size: 12)).foregroundStyle(Siris.brain)
                    Text(glance.lastNight.map(Glance.hours) ?? "–")
                        .font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(Siris.ink).minimumScaleFactor(0.6)
                    Text("of \(Glance.hours(goal))").font(.system(size: 9, weight: .semibold)).foregroundStyle(Siris.ink3)
                }
                .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct SleepMedium: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        let goal = glance.sleepGoal ?? 8
        HStack(spacing: 14) {
            SleepSmall(glance: glance, stale: stale).frame(width: 118)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("THIS WEEK").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(Siris.ink3)
                    Spacer()
                    if let avg = glance.sleepAverage {
                        Text("avg \(Glance.hours(avg))").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Siris.brain)
                    }
                }
                BarChart(days: glance.days ?? [], value: \.sleepHours, goal: goal, colors: night, top: max(goal * 1.2, 9))
            }
            .padding(10)
            .glassPanel()
        }
    }
}

struct SleepGauge: View {
    let glance: Glance

    var body: some View {
        let goal = glance.sleepGoal ?? 8
        Gauge(value: min(glance.lastNight ?? 0, goal), in: 0...goal) {
            Image(systemName: "moon.fill")
        } currentValueLabel: {
            Text(glance.lastNight.map { String(format: "%.1f", $0) } ?? "–")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

// MARK: - Activity

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSActivity", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/fitness") { g, family in
                switch family {
                case .accessoryCircular: StepsGauge(glance: g)
                case .systemSmall: ActivitySmall(glance: g, stale: entry.stale)
                default: ActivityMedium(glance: g, stale: entry.stale)
                }
            }
        }
        .configurationDisplayName("Activity")
        .description("Steps, exercise and mindful minutes today, as rings, and the week's steps.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

enum ActivityGoals {
    static let steps = 10_000.0
    static let exercise = 30.0
    static let mindful = 10.0
}

/// Three rings inside one another: steps, exercise and mindful minutes.
struct ActivityRings: View {
    let day: Glance.Day?
    let size: CGFloat

    var body: some View {
        let w = size * 0.11
        ZStack {
            GlowRing(fraction: (day?.steps ?? 0) / ActivityGoals.steps, colors: [Siris.accentStrong, Siris.accent], lineWidth: w)
            GlowRing(fraction: (day?.exerciseMinutes ?? 0) / ActivityGoals.exercise, colors: [Siris.accent, Siris.mint], lineWidth: w)
                .padding(w * 1.35)
            GlowRing(fraction: (day?.mindfulMinutes ?? 0) / ActivityGoals.mindful, colors: [Siris.brain.opacity(0.7), Siris.brain], lineWidth: w)
                .padding(w * 2.7)
        }
        .frame(width: size, height: size)
    }
}

struct ActivitySmall: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        let day = glance.today
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "Activity", stale: stale)
            HStack(spacing: 8) {
                ActivityRings(day: day, size: 76)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Glance.compact(day?.steps ?? 0)).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Siris.ink)
                Text("steps").font(.system(size: 10, weight: .semibold)).foregroundStyle(Siris.ink3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct ActivityMedium: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        let day = glance.today
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Activity", stale: stale)
                ActivityRings(day: day, size: 84)
                    .frame(maxWidth: .infinity)
            }
            .frame(width: 104)
            VStack(alignment: .leading, spacing: 5) {
                RingLegend(color: Siris.accent, label: "Steps", value: Glance.compact(day?.steps ?? 0))
                RingLegend(color: Siris.mint, label: "Exercise", value: "\(Int(day?.exerciseMinutes ?? 0)) min")
                RingLegend(color: Siris.brain, label: "Mindful", value: "\(Int(day?.mindfulMinutes ?? 0)) min")
                BarChart(days: glance.days ?? [], value: \.steps, goal: ActivityGoals.steps, colors: [Siris.accentStrong, Siris.accent],
                         top: max(((glance.days ?? []).compactMap(\.steps).max() ?? 0) * 1.1, ActivityGoals.steps * 1.2))
                    .padding(.top, 2)
            }
        }
    }
}

struct RingLegend: View {
    let color: Color
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6).shadow(color: color, radius: 3)
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Siris.ink2)
            Spacer(minLength: 4)
            Text(value).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Siris.ink)
        }
    }
}

struct StepsGauge: View {
    let glance: Glance

    var body: some View {
        Gauge(value: min(glance.today?.steps ?? 0, ActivityGoals.steps), in: 0...ActivityGoals.steps) {
            Image(systemName: "figure.walk")
        } currentValueLabel: {
            Text(Glance.compact(glance.today?.steps ?? 0))
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

// MARK: - Agenda

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSAgenda", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/week") { g, family in
                AgendaView(glance: g, stale: entry.stale, rows: family == .systemLarge ? 6 : 3)
            }
        }
        .configurationDisplayName("Agenda")
        .description("The rest of today, as a timeline.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct AgendaView: View {
    let glance: Glance
    let stale: Bool
    let rows: Int

    var body: some View {
        let items = Array((glance.agenda ?? []).prefix(rows))
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "Today", stale: stale)
                Spacer()
                Text(Date(), format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Siris.ink3)
            }
            if items.isEmpty {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 22, weight: .semibold)).foregroundStyle(Siris.mint)
                        .shadow(color: Siris.mint.opacity(0.6), radius: 8)
                    Text(glance.agenda == nil ? "Your calendar didn't answer." : "Clear for the rest of today")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Siris.ink)
                }
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        AgendaRow(item: item, last: i == items.count - 1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// One event on the timeline: its time, a glowing node on the line (filled when it's on now), and the event in glass.
struct AgendaRow: View {
    let item: Glance.AgendaItem
    let last: Bool

    var body: some View {
        let on = item.isOn(at: Date())
        HStack(alignment: .top, spacing: 8) {
            Text(item.startDate.map { $0.formatted(date: .omitted, time: .shortened) } ?? "")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(on ? Siris.accent : Siris.ink2)
                .frame(width: 52, alignment: .trailing)
                .padding(.top, 7)
            VStack(spacing: 0) {
                Circle()
                    .fill(on ? Siris.accent : Siris.glassFill)
                    .overlay(Circle().stroke(Siris.accent, lineWidth: 1.5))
                    .shadow(color: Siris.accent.opacity(on ? 0.9 : 0.4), radius: on ? 5 : 2)
                    .frame(width: 9, height: 9)
                    .padding(.top, 9)
                if !last {
                    Rectangle()
                        .fill(LinearGradient(colors: [Siris.accent.opacity(0.6), Siris.accent.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 1.5)
                }
            }
            .frame(width: 10)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if on {
                        Text("NOW").font(.system(size: 8, weight: .heavy)).tracking(0.8).foregroundStyle(Siris.accentInk)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Capsule().fill(Siris.accent))
                    }
                    Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Siris.ink).lineLimit(1)
                }
                if let place = item.location {
                    Text(place).font(.system(size: 10)).foregroundStyle(Siris.ink3).lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(radius: 11)
            .padding(.bottom, last ? 0 : 5)
        }
    }
}

// MARK: - Habits

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSHabits", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/") { g, family in
                switch family {
                case .systemSmall: HabitsSmall(glance: g, stale: entry.stale)
                default: HabitsMedium(glance: g, stale: entry.stale)
                }
            }
        }
        .configurationDisplayName("Habits")
        .description("Today's habits, ticked off, with their streaks.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HabitsSmall: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        let list = glance.habitList ?? []
        let done = list.filter(\.done).count
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: "Habits", stale: stale, tint: Siris.mint)
            ZStack {
                GlowRing(fraction: list.isEmpty ? 0 : Double(done) / Double(list.count), colors: [Siris.accent, Siris.mint], lineWidth: 9)
                VStack(spacing: -2) {
                    Text("\(done)").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(Siris.ink)
                    Text("of \(list.count)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Siris.ink3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(list.isEmpty ? "None today" : done == list.count ? "All done today" : "\(list.count - done) to go")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(done == list.count && !list.isEmpty ? Siris.mint : Siris.ink2)
                .frame(maxWidth: .infinity)
        }
    }
}

struct HabitsMedium: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        let list = Array((glance.habitList ?? []).prefix(6))
        HStack(spacing: 12) {
            HabitsSmall(glance: glance, stale: stale).frame(width: 100)
            if list.isEmpty {
                Text("No habits today").font(.system(size: 13)).foregroundStyle(Siris.ink2).frame(maxWidth: .infinity)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(Array(list.enumerated()), id: \.offset) { _, h in HabitPill(habit: h) }
                }
            }
        }
    }
}

struct HabitPill: View {
    let habit: Glance.HabitItem

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().fill(habit.done ? Siris.mint : Color.clear)
                    .overlay(Circle().stroke(habit.done ? Siris.mint : Siris.rimHigh, lineWidth: 1.2))
                    .shadow(color: habit.done ? Siris.mint.opacity(0.8) : .clear, radius: 4)
                if habit.done { Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Siris.accentInk) }
            }
            .frame(width: 15, height: 15)
            Text(habit.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(habit.done ? Siris.ink : Siris.ink2).lineLimit(1)
            Spacer(minLength: 0)
            if habit.streak >= 3 {
                HStack(spacing: 1) {
                    Image(systemName: "flame.fill").font(.system(size: 8))
                    Text("\(habit.streak)").font(.system(size: 9, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Siris.warning)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .glassPanel(radius: 10)
    }
}

// MARK: - SirisGym

struct GymWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSGym", provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry, path: "/gym") { g, family in
                switch family {
                case .accessoryRectangular: GymWeekLockScreen(glance: g)
                default: GymSmall(glance: g, stale: entry.stale)
                }
            }
        }
        .configurationDisplayName("SirisGym")
        .description("The next workout and this week's training.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

struct GymSmall: View {
    let glance: Glance
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "SirisGym", stale: stale)
            Spacer(minLength: 2)
            if glance.gym?.trainedToday == true {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 26)).foregroundStyle(Siris.mint)
                    .shadow(color: Siris.mint.opacity(0.6), radius: 8)
                Text("Trained today").font(.system(size: 15, weight: .bold)).foregroundStyle(Siris.ink)
            } else {
                Image(systemName: "dumbbell.fill").font(.system(size: 22)).foregroundStyle(Siris.accent)
                    .shadow(color: Siris.accent.opacity(0.6), radius: 8)
                Text(glance.gym?.next ?? "No routine").font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Siris.ink).lineLimit(2).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 4)
            if let week = glance.gymWeek {
                WeekStrip(week: week)
                Text(week.line).font(.system(size: 10, weight: .semibold)).foregroundStyle(Siris.ink2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// M T W T F S S, a glowing dot for each day with a workout, today ringed.
struct WeekStrip: View {
    let week: Glance.GymWeek

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let trained = i < week.days.count && week.days[i]
                VStack(spacing: 3) {
                    ZStack {
                        Circle().fill(trained ? Siris.accent : Siris.hairline)
                            .shadow(color: trained ? Siris.accent.opacity(0.8) : .clear, radius: 3)
                        if i == week.today { Circle().stroke(Siris.ink, lineWidth: 1).padding(-2.5) }
                    }
                    .frame(width: 9, height: 9)
                    Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.system(size: 8, weight: .bold))
                        .foregroundStyle(i == week.today ? Siris.ink : Siris.ink3)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct GymWeekLockScreen: View {
    let glance: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("SirisGym").font(.caption2.weight(.semibold))
            Text(glance.gym?.trainedToday == true ? "Trained today" : glance.gym?.next ?? "No routine")
                .font(.headline).lineLimit(1).widgetAccentable()
            if let week = glance.gymWeek { Text(week.line).font(.caption).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Charts

/// The week as bars: each day's value against a dashed goal line, today brightest, the day's initial underneath.
struct BarChart: View {
    let days: [Glance.Day]
    let value: KeyPath<Glance.Day, Double?>
    let goal: Double?
    let colors: [Color]
    let top: Double

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottomLeading) {
                    if let goal, top > 0 {
                        Path { p in
                            let y = h - h * min(goal / top, 1)
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                        .stroke(Siris.ink3.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                            let v = day[keyPath: value] ?? 0
                            let isToday = i == days.count - 1
                            let met = goal.map { v >= $0 } ?? false
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(v > 0
                                      ? AnyShapeStyle(LinearGradient(colors: met ? [colors.first ?? Siris.accent, Siris.mint] : colors,
                                                                     startPoint: .bottom, endPoint: .top))
                                      : AnyShapeStyle(Siris.hairline))
                                .opacity(isToday || v == 0 ? 1 : 0.7)
                                .shadow(color: (colors.last ?? Siris.accent).opacity(isToday ? 0.8 : 0.3), radius: isToday ? 4 : 2)
                                .frame(height: max(h * min(v / max(top, 1), 1), 3))
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            HStack(spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                    Text(day.initial).font(.system(size: 8, weight: .bold))
                        .foregroundStyle(i == days.count - 1 ? Siris.ink : Siris.ink3)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
