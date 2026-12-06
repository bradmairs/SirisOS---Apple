import SwiftUI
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
