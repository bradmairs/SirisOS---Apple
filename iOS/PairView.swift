import SwiftUI
import SirisKit

/// First launch: the server's address and a code from SirisOS → Security → iPhone and Watch apps.
struct PairView: View {
    @EnvironmentObject var model: AppModel
    @State private var server = ""
    @State private var code = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        Form {
            if let notice = model.notice {
                Section { Text(notice).foregroundStyle(.orange) }
            }
            Section {
                TextField("sirisos.home", text: $server)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Server")
            } footer: {
                Text("Your SirisOS address, as you open it in Safari. Away from home, connect your VPN first.")
            }
            Section {
                TextField("ABCD-EFGH", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.title3.monospaced())
            } header: {
                Text("Pairing code")
            } footer: {
                Text("In SirisOS, open Security and tap Pair a device. The code lasts ten minutes.")
            }
            Section {
                Button {
                    Task { await pair() }
                } label: {
                    if busy { ProgressView() } else { Text("Pair this iPhone") }
                }
                .disabled(busy || server.isEmpty || code.count < 8)
            }
            if let problem {
                Section { Text(problem).foregroundStyle(.red) }
            }
        }
        .navigationTitle("SirisOS")
    }

    private func pair() async {
        busy = true
        problem = nil
        defer { busy = false }
        do {
            try await model.pair(server: server, code: code)
            model.notice = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
