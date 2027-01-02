import SwiftUI
import UIKit
import WidgetKit
import SirisKit

@main
struct SirisOSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)  // 0.17.1: SirisOS is dark, so the glass and the bar are too (as in SETSTRA)
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-LiveActivityPreview") { GymLiveActivity.shared.preview(); return }
                    #endif
                    await model.start()
                }
                .onChange(of: phase) { _, now in
                    if now == .active {
                        AppLock.shared.cameBack()
                        Task { await model.cameBack() }
                    }
                    if now == .background {
                        // 0.8.0: with the Watch's workout mirrored here, keep in step while the phone's locked.
                        if !WorkoutMirror.shared.isMirroring { model.gymSync.stop() }
                        AppLock.shared.wentAway()
                        Notifier.shared.scheduleRefresh()
                        // 0.18.0: what changed in the app (a tick, a task) shows in the widgets once you leave it.
                        WidgetCenter.shared.reloadAllTimelines()
                        Task { await WristSync.shared.leaving() }  // 0.31.0: and on the Watch
                    }
                }
                .onOpenURL { url in
                    // 0.18.0: a widget's tap, "sirisos://open?path=/tasks".
                    guard let path = AppLink.path(from: url) else { return }
                    if let own = QuickAction.widget(path) {  // 0.21.0: the Fuel widget; 0.25.0: Quick actions
                        Task { await model.whenReady(); model.requested = own }
                        return
                    }
                    Task { await model.openWhenReady(path) }
                }
                .overlay { LockOverlay() }
        }
    }
}

/// Home Screen quick actions (long-press the app icon): "SETSTRA and settings" opens the app's own screens.
enum QuickAction {
    static let native = "com.bradmairs.sirisos.native"
    static let trip = "com.bradmairs.sirisos.trip"  // 0.13.0: the car logbook
    static let receipt = "com.bradmairs.sirisos.receipt"
    static let fuel = "com.bradmairs.sirisos.fuel"  // 0.21.0: a fill-up, from the widget
    static let work = "com.bradmairs.sirisos.work"  // 0.14.0: Work's Now tracker
    static let photos = "com.bradmairs.sirisos.photo-receipts"  // 0.29.0: from its notification
    static let settings = "com.bradmairs.sirisos.settings"  // 0.20.0: asked for by SirisOS's page, not on the icon
    static let notification = Notification.Name("SirisOSQuickAction")
    /// 0.25.0: the app's own screen a widget's link opens; nil for SirisOS's pages.
    static func widget(_ path: String) -> String? {
        [AppLink.fillUp: fuel, AppLink.trip: trip, AppLink.receipt: receipt, AppLink.photoReceipts: photos][path]
    }
    @MainActor static var pending: String?

    @MainActor static func install() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(type: work, localizedTitle: "Switch task", localizedSubtitle: "Work's timer",
                                      icon: UIApplicationShortcutIcon(systemImageName: "timer"), userInfo: nil),
            UIApplicationShortcutItem(type: trip, localizedTitle: "Log a work trip", localizedSubtitle: "Odometer, start and end",
                                      icon: UIApplicationShortcutIcon(systemImageName: "car"), userInfo: nil),
            UIApplicationShortcutItem(type: receipt, localizedTitle: "Car receipt", localizedSubtitle: "SirisAI reads it",
                                      icon: UIApplicationShortcutIcon(systemImageName: "doc.text.viewfinder"), userInfo: nil),
            UIApplicationShortcutItem(type: native, localizedTitle: "SETSTRA and settings", localizedSubtitle: "The app's own screens",
                                      icon: UIApplicationShortcutIcon(systemImageName: "gearshape"), userInfo: nil),
        ]
    }

    /// 0.13.0: the car screen a quick action or Siri asked for, if any.
    static func car(_ type: String?) -> CarSheet? {
        switch type {
        case trip: return .trip
        case receipt: return .receipt
        case fuel: return .fuel
        case photos: return .photos
        default: return nil
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// HealthKit can launch the app in the background with new data: listen straight away (0.3.0).
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated {
            // 0.8.0: first, so a workout started on the Watch can launch the app and keep it running.
            WorkoutMirror.shared.onStart = { Task { @MainActor in await AppModel.shared.mirrorStarted() } }
            WorkoutMirror.shared.onEnd = { Task { @MainActor in AppModel.shared.mirrorEnded() } }
            WorkoutMirror.shared.listen()
            HealthSync.shared.startObserving()
            Notifier.shared.start()  // 0.4.0: notifications and background refresh
            GymLiveActivity.shared.install()  // 0.11.0: the Lock Screen's buttons
            WorkLiveActivity.shared.install()  // 0.14.0: Work's timer
            RemindersSync.shared.start()  // 0.28.0: Apple Reminders
            PhotoReceiptsSync.shared.start()  // 0.29.0: its nightly look, registered before launch ends
            AppModel.shared.watch.activate()  // 0.31.0: iOS can start the app in the background for the Watch
        }
        return true
    }

    /// 0.28.0: SirisOS woke the app, with nothing to show: a task changed there and is waiting for Reminders.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard userInfo["sync"] as? String == "reminders" else { return .noData }
        await RemindersSync.shared.syncInBackground()
        return .newData
    }

    /// 0.12.0: the push token, for instant notifications through Apple.
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await Notifier.shared.gotPushToken(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // No push (the simulator, or no network): notifications are collected as before.
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { MainActor.assumeIsolated { QuickAction.pending = item.type } }
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        NotificationCenter.default.post(name: QuickAction.notification, object: item.type)
        completionHandler(true)
    }
}

/// The iPhone app's state: the pairing, the outbox of workouts from the Watch, and the Watch link.
@MainActor
final class AppModel: ObservableObject {
    /// One model, so a workout mirrored from the Watch reaches it even when iOS starts the app in the background.
    static let shared = AppModel()

    let api = APIClient(store: KeychainCredentialStore())
    let outbox = Outbox.standard()
    let watch = PhoneConnector()

    /// 0.13.1: read from the Keychain as the app starts, so SirisOS's screen (and its page) is there from the first
    /// frame, not the pairing screen for a moment first. `start()` reads it again.
    @Published var paired = KeychainCredentialStore().load() != nil
    @Published var server: String = ""
    @Published var waiting = 0
    @Published var notice: String?
    /// Whether the app or the server needs updating to work together (SirisOS 12.22 handshake).
    @Published var compatibility: String?
    @Published var serverVersion: String?
    @Published var serverUpdate: ServerUpdates?
    /// The workout running on the Watch, live (0.4.0).
    @Published var live = LiveWorkoutFeed()
    @Published var showingLive = false
    @Published var gymUnit = "kg"
    /// 0.13.1: a Home Screen quick action or Siri asked for a screen, once SirisOS knows it's paired.
    @Published var requested: String?
    /// 0.13.1: until start-up's work is done, coming back to the app has nothing more to do (start-up does it).
    private var launching = true

    init() {
        watch.onSession = { [weak self] session in
            Task { @MainActor in await self?.received(session) }
        }
        watch.onLive = { [weak self] message in
            let copy = message  // property-list values only
            Task { @MainActor in self?.receiveLive(copy) }
        }
    }

    /// SirisOS itself, in a web view (0.2.0). Made once and kept, so switching away doesn't reload it.
    lazy var web: WebShell = {
        let shell = WebShell(api: api) { [weak self] in
            Task { @MainActor in await self?.lostPairing() }
        }
        shell.onGymChange = { [weak self] in self?.gymSync.lookSoon() }
        return shell
    }()

    /// 0.5.0: the SirisGym workout in progress, the same on the Watch and in SirisOS.
    lazy var gymSync = GymSync(api: api, watch: watch, model: self)

    /// 0.18.0: open one of SirisOS's pages once start-up knows the pairing (a widget's tap can launch the app).
    func openWhenReady(_ path: String) async {
        await whenReady()
        NotificationCenter.default.post(name: Notifier.open, object: path)
    }

    func whenReady() async {
        var waited = 0
        while launching && waited < 40 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
    }

    func start() async {
        paired = await api.isPaired
        server = await api.credentials?.server.host ?? ""
        watch.activate()
        QuickAction.install()
        OldHealthFile.remove()  // 0.26.1
        // 0.13.1: a quick action that launched the app waited here for the pairing to be known; before, it was
        // thrown away because the app didn't know it was paired yet, so the app opened as if it hadn't been asked.
        if let asked = QuickAction.pending, paired { requested = asked }
        QuickAction.pending = nil
        // 0.13.1: SirisOS's page first. The rest waits until it shows (3 s at most), so it doesn't hold the page up,
        // and runs once: coming back to the app at launch used to start all of it a second time alongside.
        if paired { await web.shown(within: 3) }
        await checkVersions()
        await flush()
        await syncWatch()
        if paired { gymSync.start() }
        launching = false
        Task { await RemindersSync.shared.sync() }  // 0.28.0: beside the others, never holding them up
        await HealthSync.shared.askForNewTypes()  // 0.15.0
        await HealthSync.shared.syncIfDue()
        await WristSync.shared.push()  // 0.31.0
        await Notifier.shared.cameBack()
        await TrailPhotoSync.shared.syncIfDue(api: api)
        Task { await PhotoReceiptsSync.shared.syncIfDue() }  // 0.29.0: slow, so beside the others
        await WorkLiveActivity.shared.refresh()  // 0.14.0
        await RemindersSync.shared.askOnce()  // 0.28.0: last, so its question holds up nothing
    }

    /// 0.8.0: the Watch started a workout and mirrored it here (iOS may have just started the app for it): link up and
    /// follow it, foreground or not.
    func mirrorStarted() async {
        paired = await api.isPaired
        watch.activate()
        if paired { gymSync.start() }
        gymSync.lookSoon()
    }

    /// The mirrored workout ended: in the background there's nothing more to keep in step.
    func mirrorEnded() {
        // 0.12.7: the Watch's Health workout has stopped, so the workout's over. Its own "ended" message usually
        // follows; if it hasn't in a few seconds (out of reach), the live bar goes anyway.
        if let id = live.workout?.id {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let still = self.live.workout, still.id == id else { return }
                self.live.end(id, how: still.setsLogged > 0 ? ActiveEnd.finished.rawValue : ActiveEnd.discarded.rawValue)
            }
        }
        gymSync.lookSoon()
        if UIApplication.shared.applicationState == .background { gymSync.stop() }
    }

    /// Back in the app: send anything waiting, give the Watch today's plan, and send Apple Health.
    func cameBack() async {
        guard !launching else { return }  // 0.13.1: start-up is doing all this already
        if paired { await web.renew(); gymSync.start() }
        await flush()
        Task { await RemindersSync.shared.sync() }  // 0.28.0
        await syncWatch()
        await HealthSync.shared.syncIfDue()
        await WristSync.shared.push()  // 0.31.0
        await Notifier.shared.cameBack()
        await TrailPhotoSync.shared.syncIfDue(api: api)  // 0.10.0
        Task { await PhotoReceiptsSync.shared.syncIfDue() }  // 0.29.0
        await WorkLiveActivity.shared.refresh()  // 0.14.0: what's running on Work's timer
        await RemindersSync.shared.askOnce()
    }

    /// Today's SirisGym plan to the Watch, without opening the SirisGym screen (0.2.0).
    func syncWatch() async {
        guard await api.isPaired else { return }
        guard let overview = try? await api.gymOverview() else { return }
        gymUnit = overview.settings.unit
        if let active = overview.active, let plan = try? await api.gymPlan(routine: active.routine, day: active.next_day) {
            watch.send(plan: plan, unit: overview.settings.unit)
        } else {
            watch.send(plan: nil, unit: overview.settings.unit)
        }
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
        await syncWatch()
        await Notifier.shared.cameBack()  // 0.20.0: asks to turn notifications on, the first time
    }

    func forget() async {
        await api.forget()
        PageSession.forget()  // 0.13.1
        paired = false
        server = ""
    }

    /// The server said this device was unpaired: back to the pairing screen.
    func lostPairing() async {
        await forget()
        notice = APIError.unpaired.localizedDescription
    }

    /// A live update from the Watch. A new workout opens the live screen.
    func receiveLive(_ message: [String: Any]) {
        let before = live.workout?.id
        live.receive(message)
        guard paired else { return }
        // The live screen opens for a workout started on the Watch. One started on the phone is already on screen
        // there (the pill at the bottom still opens the live screen).
        if let now = live.workout?.id, now != before, gymSync.doc?.id != now { showingLive = true }
        gymSync.received(message)
    }

    func received(_ session: GymSession) async {
        // 0.5.0: saved as the workout SirisOS has in progress, with the Watch's sets ticked. With no signal (or an
        // older SirisOS) it waits in the outbox as the Watch's own copy, as before.
        if await gymSync.save(session) {
            notice = "Workout saved to SETSTRA."
            return
        }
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
        if sent > 0 { notice = sent == 1 ? "Workout saved to SETSTRA." : "\(sent) workouts saved to SETSTRA." }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var showingNative = false
    @State private var nativeTab = NativeScreens.Tab.gym
    @State private var car: CarSheet?

    var body: some View {
        Group {
            if model.paired {
                SirisOSScreen(web: model.web, showNative: { nativeTab = .gym; showingNative = true })
                    .overlay(alignment: .bottom) { LivePill() }
                    .sheet(isPresented: $showingNative) { NativeScreens(tab: $nativeTab) }
                    .fullScreenCover(isPresented: $model.showingLive) { LiveWorkoutView() }
                    .background {
                        // 0.13.0: on its own view, so it never fights the sheet above.
                        Color.clear.sheet(item: $car) { which in
                            switch which {
                            case .trip: CarTripView()
                            case .receipt: CarReceiptView(openCamera: true)
                            case .fuel: FuelFillView()
                            case .photos: PhotoReceiptsView(askStraightAway: true)
                            }
                        }
                    }
            } else {
                NavigationStack { PairView() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ShakeToUndo.shaken)) { _ in
            Task { await ShakeToUndo.shared.shaken(model) }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notifier.open)) { note in
            if let path = note.object as? String, model.paired {
                if path == AppLink.photoReceipts { show(QuickAction.photos); return }  // 0.29.0: only the app can delete photos
                showingNative = false
                model.showingLive = false
                model.web.open(path: path)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: QuickAction.notification)) { note in
            // The app was already running: straight there. (At launch, start-up hands it over once it knows the pairing.)
            guard let type = note.object as? String, model.paired else { return }
            QuickAction.pending = nil
            show(type)
        }
        .onChange(of: model.requested) { _, asked in
            guard let asked else { return }
            model.requested = nil
            show(asked)
        }
    }
}

extension RootView {
    /// 0.13.0: a car screen, over whatever else is showing.
    func open(_ which: CarSheet) {
        showingNative = false
        model.showingLive = false
        car = which
    }

    /// 0.13.1: the screen a quick action or Siri asked for. At launch SirisOS's screen has only just appeared, so it
    /// waits a moment for it to be ready to show a sheet; and with Face ID on, it waits until SirisOS is unlocked, so
    /// the app's own screens never show over the lock.
    func show(_ type: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            let lock = AppLock.shared
            let giveUp = Date().addingTimeInterval(60)
            while lock.enabled && lock.locked && Date() < giveUp {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard model.paired, !(lock.enabled && lock.locked) else { return }
            if type == QuickAction.work {
                car = nil
                showingNative = false
                model.showingLive = false
                model.web.open(path: "/work")
            } else if type == QuickAction.native || type == QuickAction.settings {
                car = nil
                model.showingLive = false
                nativeTab = type == QuickAction.settings ? .settings : .gym
                showingNative = true
            } else if let which = QuickAction.car(type) {
                open(which)
            }
        }
    }
}

/// SirisOS, full screen. If it can't be reached, say why, with a way to try again or open the app's own screens.
struct SirisOSScreen: View {
    @ObservedObject var web: WebShell
    let showNative: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // 0.17.1: on iOS 26, once SirisOS (12.47) has sent its tabs, they're in Apple's own tab bar, as in SETSTRA.
            if WebShell.nativeTabs, !web.tabs.tabs.isEmpty {
                SirisOSTabs(web: web)
            } else {
                WebHost(shell: web).ignoresSafeArea()
            }
            switch web.state {
            case .loading:
                ProgressView().tint(.white)
            case .failed(let why):
                ContentUnavailableView {
                    Label("Can't reach SirisOS", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("\(why)\n\nAway from home, connect your VPN first.")
                } actions: {
                    Button("Try again") { Task { await web.load() } }.buttonStyle(SirisButtonStyle()).frame(maxWidth: 260)
                    Button("SETSTRA and settings", action: showNative)
                }
                .background(Color.black)
                .environment(\.colorScheme, .dark)
            case .ready:
                EmptyView()
            }
        }
        .task { await web.load() }
    }
}

/// The app's own screens: SirisGym (the plan for the Watch, the outbox) and Settings.
struct NativeScreens: View {
    enum Tab { case gym, settings }
    @Binding var tab: Tab

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { GymView() }
                .tabItem { Label("SETSTRA", systemImage: "dumbbell") }
                .tag(Tab.gym)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
    }
}

/// Face ID over everything while SirisOS is locked (0.4.0).
struct LockOverlay: View {
    @ObservedObject var lock = AppLock.shared

    var body: some View {
        if lock.enabled && lock.locked {
            LockScreen().transition(.opacity)
        }
    }
}
