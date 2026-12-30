import SwiftUI
import UIKit
import WebKit
import LocalAuthentication
import SirisKit

/// The whole of SirisOS in the app (0.2.0, SirisOS 12.23): the web app in a web view, signed in with this iPhone's
/// paired-device session.
///
/// - Before a page loads, a script puts the device session where the web app looks for one (localStorage
///   `sirisos.token` / `sirisos.user`), only on the paired server's own pages.
/// - A session lasts an hour. When SirisOS says one has run out, the web app posts `{type: "session"}` to
///   `webkit.messageHandlers.sirisos`, and gets a fresh one back from here.
/// - Links to other sites open in Safari.
@MainActor
final class WebShell: NSObject, ObservableObject {
    enum State: Equatable { case loading, ready, failed(String) }

    @Published private(set) var state: State = .loading
    let webView: WKWebView
    private let api: APIClient
    private let onUnpaired: () -> Void
    private var server: URL?
    /// 0.5.0: the web app changed the SirisGym workout in progress (`{type: "gym"}`).
    var onGymChange: (() -> Void)?
    /// 0.17.0: SirisOS's tabs, for the app's own Liquid Glass bar (SirisOS 12.47). `.none` until the page sends them.
    @Published private(set) var tabs: WebTabs = .none
    /// 0.30.0: SirisOS's top buttons, for the app's own Liquid Glass ones. `.none` until the page sends them.
    @Published private(set) var top: WebTop = .none
    /// The app draws the tab bar itself where Apple's Liquid Glass is (iOS 26); before that, SirisOS keeps its own.
    static let nativeTabs = SirisGlass.isLiquid

    init(api: APIClient, onUnpaired: @escaping () -> Void) {
        self.api = api
        self.onUnpaired = onUnpaired
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.applicationNameForUserAgent = "SirisOSApp/\(Compatibility.appVersion)"
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "sirisos")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        // 0.7.0: no swipe-right-to-go-back. SirisOS opens its menu on a swipe in from the left edge, and the back gesture
        // took that swipe first.
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        webView.isInspectable = true  // Safari → Develop → this iPhone
        #endif
        // 0.7.0: pulling up past the bottom dragged the whole page off the screen and left it blank (SirisOS scrolls
        // inside its own page, so the web view's own scroller has nothing below).
        // 0.14.3: no bounce at the top either, and no native pull-to-refresh: it dragged SirisOS's top bar and section
        // tabs down with the page and reloaded the whole app. SirisOS 12.43.1 does the pull itself: only the page
        // moves, and letting go refreshes that page.
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.bounces = false
        overscroll = webView.scrollView.observe(\.contentOffset, options: [.new]) { scroll, _ in
            MainActor.assumeIsolated { WebShell.clampBottom(scroll) }
        }
        // 0.16.0: SirisOS is an app, not a web page: no pinching it bigger or smaller, no double-tap zoom, and no
        // jumping in when a text box is tapped. The page's viewport says so (WKWebView keeps to it, unlike Safari), and
        // the scroll view won't zoom even if a page asks to.
        addBaseScripts(to: config.userContentController)
        webView.scrollView.delegate = self
        webView.scrollView.minimumZoomScale = 1
        webView.scrollView.maximumZoomScale = 1
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        // 0.28.1: every time the app is in front again, make sure the page is really there.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.checkPage() }
        }
    }

    /// Fixes the page at its own width: `maximum-scale=1, user-scalable=no` on the viewport, added before the web app
    /// runs and kept if the page replaces its viewport tag.
    static let noZoom = WKUserScript(source: """
        (function () {
          var want = "width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover";
          function fix() {
            var m = document.querySelector('meta[name="viewport"]');
            if (!m) { m = document.createElement("meta"); m.name = "viewport"; (document.head || document.documentElement).appendChild(m); }
            if (m.content !== want) m.content = want;
          }
          fix();
          document.addEventListener("DOMContentLoaded", fix);
          document.addEventListener("gesturestart", function (e) { e.preventDefault(); }, { passive: false });
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    /// 0.17.0: before SirisOS runs, tell it the app draws the tab bar, so it never shows its own first.
    static let announceTabs = WKUserScript(source: WebTabs.announce, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    /// 0.30.0: and the top bar's buttons.
    static let announceTop = WKUserScript(source: WebTop.announce, injectionTime: .atDocumentStart, forMainFrameOnly: true)

    /// The scripts every page gets: no zoom (0.16.0), and the flags for the tab bar (0.17.0) and top buttons (0.30.0).
    private func addBaseScripts(to controller: WKUserContentController) {
        controller.addUserScript(Self.noZoom)
        if Self.nativeTabs {
            controller.addUserScript(Self.announceTabs)
            controller.addUserScript(Self.announceTop)
        }
    }

    /// 0.17.0: a tab tapped on the app's bar. The lens moves at once; the page opens the screen and confirms.
    func tap(_ to: String) {
        tabs = tabs.choosing(to)
        run(WebTabs.tapScript(to))
    }

    /// 0.30.0: a top button tapped: the page presses its own.
    func tapTop(_ id: String) {
        run(WebTop.tapScript(id))
    }

    private var overscroll: NSKeyValueObservation?

    /// Keep the page from being pulled up past its end.
    static func clampBottom(_ scroll: UIScrollView) {
        let bottom = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        if scroll.contentOffset.y > bottom + 0.5 { scroll.contentOffset.y = bottom }
        if scroll.contentOffset.x != 0, scroll.contentSize.width <= scroll.bounds.width + 1 { scroll.contentOffset.x = 0 }
    }

    /// Sign in and open SirisOS (again). Safe to call more than once.
    func load() async {
        state = .loading
        dropped = false
        retries = 0
        guard let server = await api.credentials?.server else { return }
        self.server = server
        // 0.13.1: the page still has a good session from last time: open it now, and get a new one alongside, instead
        // of waiting on SirisOS before showing anything.
        if webView.url == nil, PageSession.load()?.usable(for: server) == true {
            webView.load(URLRequest(url: server))
            startRenewing()
            Task { await self.refresh(on: server) }
            return
        }
        do {
            let session = try await api.webSession()
            install(session, on: server)
            webView.load(URLRequest(url: server))
            startRenewing()
        } catch APIError.unpaired {
            onUnpaired()
        } catch is CancellationError {
            return
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Open one of SirisOS's pages ("/inbox", "/act?t=…"), from a notification.
    func open(path: String) {
        guard let server, let url = URL(string: path, relativeTo: server), isSirisOS(url) else { return }
        dropped = false  // 0.28.1: this page instead of the one that was dropped
        wanted = url
        webView.load(URLRequest(url: url))
    }

    // MARK: A page that went (0.28.1)

    /// iOS dropped the page while the app was in the background: open it again once the app is in front.
    private var dropped = false
    private var checking = false
    private var reopens = PageReopens()
    /// The page being opened, and how many more times to try if it doesn't load (the VPN can take a moment to be back).
    private var wanted: URL?
    private var retries = 0

    private enum Seen { case good, empty, notTheApp, gone, silent }

    /// Back in front: a page that was dropped, didn't load, or is there with nothing on it, is opened again.
    func checkPage() async {
        guard server != nil, !checking else { return }
        if dropped { reopen(); return }
        if case .failed = state { await load(); return }
        checking = true
        defer { checking = false }
        for attempt in 0..<2 {
            guard state == .ready, !webView.isLoading, UIApplication.shared.applicationState == .active else { return }
            switch await look() {
            case .good:
                return
            case .gone, .notTheApp:
                if state == .ready { reopen() }  // WebKit may have said so first, and it's being opened already
                return
            case .silent where webView.window?.rootViewController?.presentedViewController != nil:
                return  // it's waiting for an answer to "Are you sure?"
            case .empty, .silent:
                if attempt == 0 { try? await Task.sleep(nanoseconds: 3_000_000_000) }  // it may be drawing: look twice
            }
        }
        guard state == .ready, !webView.isLoading, UIApplication.shared.applicationState == .active else { return }
        reopen()
    }

    /// Open the page it was on (or Home, if that wasn't one of SirisOS's screens), saying it's loading until it's there.
    private func reopen() {
        dropped = false
        guard let server else { return }
        tabs = tabs.hiding
        top = top.hiding
        guard reopens.allow() else {
            state = .failed("SirisOS's page keeps closing.")
            return
        }
        state = .loading
        retries = 3
        let last = webView.url ?? wanted
        wanted = last.flatMap { isSirisOS($0) ? $0 : nil } ?? server
        openWanted()
        Task { await self.refresh(on: server) }
    }

    private func openWanted() {
        guard let wanted else { return }
        webView.load(URLRequest(url: wanted, timeoutInterval: 20))
    }

    /// Ask the page how it is. A page that's gone says so with an error, or never answers.
    private func look() async -> Seen {
        await withCheckedContinuation { done in
            let once = Once(done)
            webView.evaluateJavaScript(PageLook.script) { said, error in
                if let error {
                    once.answer((error as? WKError)?.code == .webContentProcessTerminated ? .gone : .silent)
                    return
                }
                switch PageLook(said: said as? String) {
                case .good: once.answer(.good)
                case .empty: once.answer(.empty)
                case .notTheApp: once.answer(.notTheApp)
                case nil: once.answer(.silent)
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                once.answer(.silent)
            }
        }
    }

    @MainActor
    private final class Once {
        private var done: CheckedContinuation<Seen, Never>?

        init(_ done: CheckedContinuation<Seen, Never>) { self.done = done }

        func answer(_ seen: Seen) {
            done?.resume(returning: seen)
            done = nil
        }
    }

    /// Run a line of JavaScript in SirisOS's page (0.5.0: live heart rate, "look at the workout now").
    func run(_ script: String) {
        guard state == .ready, isSirisOS(webView.url) else { return }
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    /// Keep the page on a current session: when the app comes back, and every few minutes while it's open. Only asks
    /// SirisOS for a new one once the old one is about to run out, and works with a SirisOS older than 12.23 too.
    func renew() async {
        guard state == .ready, let server else { return }
        do {
            let session = try await api.webSession()
            let source = install(session, on: server)
            _ = try? await webView.evaluateJavaScript(source)
        } catch APIError.unpaired {
            onUnpaired()
        } catch {
            // Offline: the page keeps what it has.
        }
    }

    /// A new session into the page while it opens (0.13.1), for its next load and requests.
    private func refresh(on server: URL) async {
        do {
            let session = try await api.webSession()
            let source = install(session, on: server)
            _ = try? await webView.evaluateJavaScript(source)
        } catch APIError.unpaired {
            PageSession.forget()
            onUnpaired()
        } catch {
            // Offline: the page keeps the one it has.
        }
    }

    /// 0.13.1: until the page is showing (or failed), or `seconds` at most, so the app's own start-up work waits for it.
    func shown(within seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        while state == .loading, Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private var timer: Timer?

    func startRenewing() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.renew() }
        }
    }

    /// The device session goes into the page before the web app reads it, only on SirisOS's own address.
    @discardableResult
    private func install(_ session: WebSession, on server: URL) -> String {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        addBaseScripts(to: controller)  // 0.16.0: removing the old session's script took these with it
        let origin = Self.origin(of: server)
        let source = """
        (function () {
          if (location.origin !== \(Self.js(origin))) return;
          try {
            localStorage.setItem("sirisos.token", \(Self.js(session.token)));
            localStorage.setItem("sirisos.user", \(Self.js(session.user)));
          } catch (e) {}
        })();
        """
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let until = session.until { PageSession(server: server, until: until).save() }  // 0.13.1
        return source
    }

    static func origin(of url: URL) -> String {
        var parts = URLComponents()
        parts.scheme = url.scheme
        parts.host = url.host
        parts.port = url.port
        return parts.url?.absoluteString ?? ""
    }

    /// A Swift string as a JavaScript string literal.
    static func js(_ value: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [value])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }

    private func isSirisOS(_ url: URL?) -> Bool {
        guard let url, let server else { return false }
        return Self.origin(of: url) == Self.origin(of: server)
    }
}

extension WebShell: WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, isSirisOS(message.frameInfo.request.url),
              let body = message.body as? [String: Any], let type = body["type"] as? String else {
            replyHandler(nil, nil)
            return
        }
        if type == "tabs" {  // 0.17.0: SirisOS's tab bar changed (SirisOS 12.47)
            if Self.nativeTabs, let now = WebTabs(message: body) {
                // 0.17.1: no tabs (signed out) keeps the last ones, hidden, so the tab bar isn't pulled down and rebuilt.
                let next = now.tabs.isEmpty ? tabs.signedOut : now
                if next != tabs { tabs = next }
            }
            replyHandler(nil, nil)
            return
        }
        if type == "top" {  // 0.30.0: SirisOS's top buttons changed
            if Self.nativeTabs, let now = WebTop(message: body), now != top { top = now }
            replyHandler(nil, nil)
            return
        }
        if type == "gym" {
            onGymChange?()
            replyHandler(nil, nil)
            return
        }
        if type == "tasks" {  // 0.28.0: a task changed on the page: on to Reminders (SirisOS 12.91)
            RemindersSync.shared.lookSoon()
            replyHandler(nil, nil)
            return
        }
        if type == "work" {  // 0.14.0: Work's timer changed on the page: the Lock Screen follows
            Task { await WorkLiveActivity.shared.refresh() }
            replyHandler(nil, nil)
            return
        }
        if type == "settings" {  // 0.20.0: Inbox → Notifications opens the app's Settings (SirisOS 12.55)
            AppModel.shared.requested = QuickAction.settings
            replyHandler(true, nil)
            return
        }
        if type == "faceid" {  // 0.7.0: Clarity and the journal, unlocked with the app's own Face ID (SirisOS 12.29)
            Task { replyHandler(await faceIDUnlock(), nil) }
            return
        }
        guard type == "session" else {
            replyHandler(nil, nil)
            return
        }
        Task {
            do {
                let session = try await api.webSession(fresh: true)
                replyHandler(["token": session.token, "user": session.user], nil)
            } catch APIError.unpaired {
                replyHandler(nil, nil)
                onUnpaired()
            } catch {
                replyHandler(nil, nil)
            }
        }
    }
}

extension WebShell {
    /// Face ID here, then SirisOS's unlock token for this paired iPhone. A web view can't use the passkey the browser
    /// uses (that would tie the server's address to the app), so the app does the check itself.
    func faceIDUnlock() async -> [String: Any] {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        do {
            guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Clarity and your journal") else {
                return ["error": "Face ID didn't match."]
            }
        } catch {
            return ["error": (error as? LAError)?.code == .userCancel ? "Face ID was cancelled." : "Face ID didn't work: \(error.localizedDescription)"]
        }
        do {
            let unlock = try await api.mindUnlock()
            return ["token": unlock.token, "seconds": unlock.seconds]
        } catch APIError.unpaired {
            onUnpaired()
            return ["error": "This iPhone isn't paired with SirisOS any more."]
        } catch {
            return ["error": "SirisOS didn't unlock (it needs SirisOS 12.29): \(error.localizedDescription)"]
        }
    }
}

extension WebShell: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if isSirisOS(url) || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" { return .allow }
        // Another site, a phone number, a map: hand it to iOS.
        if action.targetFrame?.isMainFrame ?? true { await UIApplication.shared.open(url) }
        return .cancel
    }

    /// 0.28.1: an answer from the server where a page should be (Health, before SirisOS 12.91.2) is never shown: Home is.
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame, let server, let url = response.response.url, isSirisOS(url), url.path.count > 1,
              PageLook.isAnswer(type: response.response.mimeType ?? "", path: url.path) else {
            return response.canShowMIMEType ? .allow : .cancel  // as WebKit does by itself
        }
        wanted = server
        Task { self.openWanted() }
        return .cancel
    }

    /// target="_blank" links: open in Safari (or in place, for SirisOS's own pages).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if isSirisOS(url) { webView.load(action.request) } else { UIApplication.shared.open(url) }
        }
        return nil
    }

    // 0.5.0: the web app's "Discard this workout?" and "Finish anyway?" are JavaScript confirms. A web view shows
    // none unless these are here (it answers "no" by itself), so neither button did anything.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor @Sendable () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(alert) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in completionHandler(alert?.textFields?.first?.text ?? "") })
        present(alert) { completionHandler(nil) }
    }

    /// 0.14.2: tap to talk. SirisOS's own pages may use the microphone without the web view asking again each time (iOS
    /// has already asked once, for the app); the camera and other sites still ask.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        var parts = URLComponents()
        parts.scheme = origin.protocol
        parts.host = origin.host
        if origin.port > 0 { parts.port = origin.port }
        decisionHandler(type == .microphone && isSirisOS(parts.url) ? .grant : .prompt)
    }

    /// Over whatever's on top (the live workout screen, a sheet). `otherwise` answers if there's nowhere to show it.
    private func present(_ alert: UIAlertController, otherwise: () -> Void) {
        var top = webView.window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard let top else { otherwise(); return }
        top.present(alert, animated: true)
    }

    /// 0.17.0: a new page (a reload, a notification's link) sends its own tabs; until then, no bar.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        tabs = tabs.hiding  // 0.17.1: hidden, not gone, so the tabs don't come down and go back up
        top = top.hiding
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        state = .ready
        retries = 0
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false  // 0.16.0: WebKit can turn it back on per page
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        let why = error as NSError
        if why.code == NSURLErrorCancelled { return }
        if why.domain == "WebKitErrorDomain", why.code == 102 { return }  // 0.28.1: turned away above, for another page
        guard state != .ready else {
            // 0.28.1: the page from before is usually still there. If it isn't, open it again.
            Task { await self.checkPage() }
            return
        }
        guard retries > 0 else {
            state = .failed(error.localizedDescription)
            return
        }
        retries -= 1
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if self.state == .loading, !self.webView.isLoading { self.openWanted() }
        }
    }

    /// iOS dropped the page. 0.28.1: it used to reload straight away and hope; in the background that often failed, and
    /// left a black screen.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        tabs = tabs.hiding
        top = top.hiding
        state = .loading
        dropped = true
        if UIApplication.shared.applicationState == .active { reopen() }
    }
}

/// 0.16.0: the web view's scroll view never zooms.
extension WebShell: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { nil }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        scrollView.pinchGestureRecognizer?.isEnabled = false
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if scrollView.zoomScale != 1 { scrollView.setZoomScale(1, animated: false) }
    }
}
