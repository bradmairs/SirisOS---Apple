import SwiftUI
import UIKit
import SirisKit

@main
struct SirisOSApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task { await model.start() }
        }
    }
}

/// The iPhone app's state: the pairing, the outbox of workouts from the Watch, and the Watch link.
@MainActor
final class AppModel: ObservableObject {
    let api = APIClient(store: KeychainCredentialStore())
    let outbox = Outbox.standard()
    let watch = PhoneConnector()

    @Published var paired = false
    @Published var server: String = ""
    @Published var waiting = 0
    @Published var notice: String?
    /// Whether the app or the server needs updating to work together (SirisOS 12.22 handshake).
    @Published var compatibility: String?
    @Published var serverVersion: String?
    @Published var serverUpdate: ServerUpdates?

    init() {
        watch.onSession = { [weak self] session in
            Task { @MainActor in await self?.received(session) }
        }
    }

    func start() async {
        paired = await api.isPaired
        server = await api.credentials?.server.host ?? ""
        watch.activate()
        await checkVersions()
        await flush()
    }

    /// Ask the server for its version, and whether a newer SirisOS is on GitHub.
    func checkVersions() async {
        guard await api.isPaired else { return }
        do {
            let info = try await api.refreshServerInfo()
            serverVersion = info.serverVersion
            compatibility = info.verdict.message
            serverUpdate = try? await api.serverUpdates()
            if serverVersion == nil { serverVersion = serverUpdate?.current }
            if let current = serverVersion, compatibility == nil {
                compatibility = Compatibility.check(server: current, appMinimum: nil).message
            }
        } catch APIError.unpaired {
            await lostPairing()
        } catch {
            // Offline: keep what we knew.
        }
    }

    func pair(server: String, code: String) async throws {
        let creds = try await api.pair(server: server, code: code, name: UIDevice.current.name, platform: "ios")
        self.server = creds.server.host ?? ""
        paired = true
        await checkVersions()
    }

    func forget() async {
        await api.forget()
        paired = false
        server = ""
    }

    /// The server said this device was unpaired: back to the pairing screen.
    func lostPairing() async {
        await forget()
        notice = APIError.unpaired.localizedDescription
    }

    func received(_ session: GymSession) async {
        await outbox.add(session)
        await flush()
    }

    /// Send any workouts waiting for SirisOS.
    func flush() async {
        guard await api.isPaired else { return }
        let api = self.api
        let sent = await outbox.flush { session in
            _ = try await api.saveGymSession(session)
        }
        waiting = await outbox.pending.count
        if sent > 0 { notice = sent == 1 ? "Workout saved to SirisGym." : "\(sent) workouts saved to SirisGym." }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.paired {
            TabView {
                NavigationStack { GymView() }
                    .tabItem { Label("SirisGym", systemImage: "dumbbell") }
                NavigationStack { SettingsView() }
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
        } else {
            NavigationStack { PairView() }
        }
    }
}
