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
