import SwiftUI
import WidgetKit
import SirisKit

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirming = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Address", value: model.server)
                LabeledContent("SirisOS", value: model.serverVersion ?? "…")
                if let update = model.serverUpdate, update.newer, let latest = update.latest {
                    Label("SirisOS \(latest) is out. Update the server (Update now in SirisOS, or make update).", systemImage: "arrow.down.circle")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Server")
            }
            if let compatibility = model.compatibility {
                Section { Text(compatibility).foregroundStyle(.orange) }
            }
            HealthSection()
            RemindersSection()  // 0.28.0
            TrailPhotosSection()
            PhotoReceiptsSection()  // 0.29.0
            NotificationsSection()
            LockSection()
            WidgetsSection()
            ShakeSection()
            WorkoutFocusSection()
            Section {
                Button("Unpair this iPhone", role: .destructive) { confirming = true }
            } footer: {
                Text("Also unpair it in SirisOS → Security, so its key stops working there too.")
            }
            Section {
                LabeledContent("App", value: version)
                Button("Check versions") { Task { await model.checkVersions() } }
            } footer: {
                Text("New app builds arrive through TestFlight.")
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Unpair this iPhone?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { Task { await model.forget() } }
        }
    }
}

/// Apple Health and Fitness to SirisOS (0.3.0).
struct HealthSection: View {
    @ObservedObject var health = HealthSync.shared

    var body: some View {
        Section {
            if !HealthSync.available {
                Text("Apple Health isn't on this device.")
            } else if health.connected {
                if let last = health.lastSynced {
                    LabeledContent("Last sent", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                if let result = health.lastResult { Text(result).font(.footnote).foregroundStyle(.secondary) }
                Button(health.syncing ? "Sending…" : "Send now") { Task { await health.sync(force: true) } }
                    .disabled(health.syncing)
                Button("Choose what SirisOS reads") { Task { await health.connect() } }
                Button("Stop sending", role: .destructive) { health.disconnect() }
            } else {
                Button("Connect Apple Health") { Task { await health.connect() } }
            }
        } header: {
            Text("Apple Health and Fitness")
        } footer: {
            Text("Steps, rings, heart rate, HRV, sleep, weight and workouts go to your SirisOS when you open the app and in the background, for readiness, training and SirisAI. Change what it can read in Settings → Health → Data Access & Devices → SirisOS.")
        }
    }
}

/// SirisOS's notifications on this iPhone (0.4.0).
struct NotificationsSection: View {
    @ObservedObject var notifier = Notifier.shared

    var body: some View {
        Section {
            if notifier.enabled {
                ForEach(NotificationTopic.allCases, id: \.self) { topic in
                    Toggle(topic.title, isOn: Binding(get: { notifier.topics.contains(topic.rawValue) },
                                                      set: { on in Task { await notifier.set(topic, on: on) } }))
                }
                LabeledContent("Arrive", value: notifier.instant ? "Instantly, through Apple" : "When the app checks")
                if let last = notifier.lastCollected {
                    LabeledContent("Last checked", value: last.formatted(date: .omitted, time: .shortened))
                }
                Button(notifier.testing ? "Sending…" : "Send a test") { Task { await notifier.test() } }
                    .disabled(notifier.testing)
                if let result = notifier.testResult { Text(result).font(.footnote).foregroundStyle(.secondary) }
                Button("Check now") { Task { await notifier.collect() } }
                Button("Turn off", role: .destructive) { Task { await notifier.disable() } }
            } else {
                Button("Turn on notifications") { Task { await notifier.enable() } }
            }
            if let problem = notifier.problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
        } header: {
            Text("Notifications")
        } footer: {
            Text("With Apple's push key on your SirisOS server (add it in Inbox → Notifications) they arrive at once. Without it, the app collects them when you open it and in the background (iOS picks when, usually within the hour). Hold one for its buttons, or to type an answer. Choose how each kind arrives in Inbox → Notifications → Every notification. SirisOS's quiet hours, roundups and daily cap apply.")
        }
    }
}

struct LockSection: View {
    @ObservedObject var lock = AppLock.shared

    var body: some View {
        Section {
            Toggle("Lock with \(AppLock.biometry)", isOn: Binding(get: { lock.enabled }, set: { on in
                if on { Task { await lock.turnOn() } } else { lock.enabled = false }
            }))
        } footer: {
            Text("Asks when SirisOS opens, and when you come back after five minutes away.")
        }
    }
}

/// 0.25.0: the Home Screen widgets' look.
struct WidgetsSection: View {
    @State private var style = WidgetStyleStore.load()
    @State private var failed = false

    var body: some View {
        Section {
            Picker("Look", selection: Binding(get: { style }, set: { chosen in
                failed = !WidgetStyleStore.save(chosen)
                style = WidgetStyleStore.load()
                WidgetCenter.shared.reloadAllTimelines()
            })) {
                ForEach(WidgetStyle.allCases) { Text($0.label).tag($0) }
            }
            if failed { Text("Couldn't save that. Try again.").font(.footnote).foregroundStyle(.orange) }
        } header: {
            Text("Widgets")
        } footer: {
            Text("For every SirisOS widget on your Home Screen. The Lock Screen uses its own colours.")
        }
    }
}

/// 0.9.0: apps can't turn a Focus on, but iOS turns the Fitness Focus on by itself when a workout starts on the Watch,
/// and a SirisGym workout is a real Health workout on the Watch (mirrored to this iPhone since 0.8.0).
struct WorkoutFocusSection: View {
    var body: some View {
        Section {
            Text("On your iPhone: Settings → Focus → Fitness (add it with + if it isn't there) → Set a Schedule → Workout, then turn on When a Workout Starts. A SETSTRA workout is a real Watch workout, so starting one on either device should turn the Fitness Focus on until it ends (on the Watch too, with Share Across Devices on).")
                .font(.footnote)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: url)
            }
        } header: {
            Text("Fitness Focus during a workout")
        }
    }
}
