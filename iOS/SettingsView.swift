import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirming = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        Form {
            Section("Server") {
                LabeledContent("Address", value: model.server)
            }
            Section {
                Button("Unpair this iPhone", role: .destructive) { confirming = true }
            } footer: {
                Text("Also unpair it in SirisOS → Security, so its key stops working there too.")
            }
            Section {
                LabeledContent("Version", value: version)
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Unpair this iPhone?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { Task { await model.forget() } }
        }
    }
}
