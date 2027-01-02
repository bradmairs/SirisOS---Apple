import SwiftUI
import WidgetKit
import SirisKit

// 0.31.0: SirisOS on the watch face and in the Smart Stack. It draws the last numbers the Watch app kept (`WristStore`);
// the iPhone sends new ones as they change. Yesterday's are never shown as today's: after midnight it's a dash until
// today's arrive. Only figures, never a habit's name: a watch face is there for anyone to see.

@main
struct SirisFaces: WidgetBundle {
    var body: some Widget {
        ReadinessFace()
        BatteryFace()
        StrainFace()
        HabitsFace()
        AllFace()
        AskFace()
    }
}

struct FaceEntry: TimelineEntry {
    let date: Date
    let face: WristFace?
}

struct FaceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: Date(), face: WristFace.sample) }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        let now = Date()
        completion(FaceEntry(date: now, face: context.isPreview ? WristFace.sample : WristStore.load()?.on(now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        let face = WristStore.load()?.on(now)
        completion(Timeline(entries: [FaceEntry(date: now, face: face), FaceEntry(date: midnight, face: nil)], policy: .never))
    }
}

/// One figure as a ring, a corner gauge, or a line of text.
struct FigureView: View {
    @Environment(\.widgetFamily) private var family
    let name: String
    let symbol: String
    let value: Double?
    let text: String
    let range: ClosedRange<Double>
    let tint: Color

    private var clamped: Double { min(max(value ?? range.lowerBound, range.lowerBound), range.upperBound) }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("\(name) \(text)", systemImage: symbol)
            case .accessoryCorner:
                Text(text).font(.system(.title3, design: .rounded).weight(.bold)).widgetCurvesContent()
                    .widgetLabel { Gauge(value: clamped, in: range) { Text(name) }.tint(tint) }
            default:
                Gauge(value: clamped, in: range) {
                    Image(systemName: symbol)
                } currentValueLabel: {
                    Text(text)
                }
                .gaugeStyle(.accessoryCircular)
                .tint(tint)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value == nil ? "Not known yet" : text)
        .containerBackground(for: .widget) { Color.clear }
    }
}

private func whole(_ n: Double?) -> String { n.map { "\(Int($0.rounded()))" } ?? "–" }

private let small: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryInline]

struct ReadinessFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisReadiness", provider: FaceProvider()) { e in
            FigureView(name: "Readiness", symbol: "figure.mind.and.body", value: e.face?.readiness?.score, text: whole(e.face?.readiness?.score),
                       range: 0...100, tint: Siris.accent)
                .widgetURL(WristPage.home)
        }
        .configurationDisplayName("Readiness").description("This morning's readiness.").supportedFamilies(small)
    }
}

struct BatteryFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisBattery", provider: FaceProvider()) { e in
            FigureView(name: "Battery", symbol: "bolt.fill", value: e.face?.battery?.now, text: whole(e.face?.battery?.now),
                       range: 0...100, tint: Siris.mint)
                .widgetURL(WristPage.home)
        }
        .configurationDisplayName("Battery").description("The energy you have left today.").supportedFamilies(small)
    }
}

struct StrainFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisStrain", provider: FaceProvider()) { e in
            FigureView(name: "Strain", symbol: "flame.fill", value: e.face?.strain?.today,
                       text: e.face?.strain.map { Glance.number($0.today) } ?? "–", range: 0...21, tint: Siris.ink)
                .widgetURL(WristPage.home)
        }
        .configurationDisplayName("Strain").description("How hard today has been, out of 21.").supportedFamilies(small)
    }
}

struct HabitsFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisHabits", provider: FaceProvider()) { e in
            let habits = e.face?.habits ?? []
            FigureView(name: "Habits left", symbol: "checkmark", value: habits.isEmpty ? nil : Double(e.face?.habitsDone ?? 0),
                       text: habits.isEmpty ? "–" : "\(e.face?.habitsLeft ?? 0)", range: 0...Double(max(habits.count, 1)), tint: Siris.mint)
                .widgetURL(WristPage.habits.url)
        }
        .configurationDisplayName("Habits left").description("How many habits are left today. Tap to tick one.").supportedFamilies(small)
    }
}

/// All four, for a large space on the face and the Smart Stack.
struct AllFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisAll", provider: FaceProvider()) { e in
            AllFaceView(entry: e).widgetURL(WristPage.home).containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("SirisOS").description("Readiness, battery, strain and habits left.").supportedFamilies([.accessoryRectangular])
    }
}

struct AllFaceView: View {
    let entry: FaceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 0) {
                figure("Ready", whole(entry.face?.readiness?.score), Siris.accent)
                figure("Battery", whole(entry.face?.battery?.now), Siris.mint)
                figure("Strain", entry.face?.strain.map { Glance.number($0.today) } ?? "–", Siris.ink)
            }
            Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var line: String {
        guard let face = entry.face else { return "Waiting for your iPhone" }
        let habits = face.habitsLine.map { face.habitsLeft == 0 ? "Habits all done" : "\($0) of \(face.habits.count) habits" }
        let at = face.updated.map { $0.formatted(date: .omitted, time: .shortened) }
        return [habits, at].compactMap { $0 }.joined(separator: " · ")
    }

    private func figure(_ name: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(tint).widgetAccentable()
            Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A way straight to SirisAI.
struct AskFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisAsk", provider: FaceProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill").font(.title3.weight(.semibold)).foregroundStyle(Siris.accent).widgetAccentable()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ask SirisAI")
            .widgetURL(WristPage.ask.url)
            .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Ask SirisAI").description("Opens SirisAI, ready to talk to.").supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}
