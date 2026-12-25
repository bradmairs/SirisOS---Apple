import SwiftUI
import WidgetKit
import SirisKit

/// 0.21.0: a button for the pump: a tap opens the app's fill-up screen. It shows nothing from the server, so it's always
/// ready, on the Home Screen or the Lock Screen.
struct FuelEntry: TimelineEntry {
    let date: Date
}

struct FuelProvider: TimelineProvider {
    func placeholder(in context: Context) -> FuelEntry { FuelEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (FuelEntry) -> Void) { Look.refresh(); completion(FuelEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FuelEntry>) -> Void) {
        Look.refresh()
        completion(Timeline(entries: [FuelEntry(date: Date())], policy: .never))
    }
}

struct FuelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SirisOSFuel", provider: FuelProvider()) { _ in FuelWidgetView() }
            .configurationDisplayName("Fill-up")
            .description("Log fuel at the pump: litres, cost and odometer.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct FuelWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "fuelpump.fill").font(.title3)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "Car", stale: false)
                    Spacer(minLength: 0)
                    Image(systemName: "fuelpump.fill").font(.system(size: 34, weight: .semibold)).foregroundStyle(Look.accent)
                    Text("Log a fill-up").font(Look.figure(15)).foregroundStyle(Look.ink)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Log a fill-up")
        .widgetURL(AppLink.url(AppLink.fillUp))
        .containerBackground(for: .widget) { WidgetBackdrop(family: family) }
    }
}
