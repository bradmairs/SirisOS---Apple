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
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulled(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        // 0.7.0: pulling up past the bottom dragged the whole page off the screen and left it blank (SirisOS scrolls
        // inside its own page, so the web view's own scroller has nothing below). Pull-to-refresh at the top stays.
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.bounces = true
        overscroll = webView.scrollView.observe(\.contentOffset, options: [.new]) { scroll, _ in
            MainActor.assumeIsolated { WebShell.clampBottom(scroll) }
        }
    }

    private var overscroll: NSKeyValueObservation?

    /// Keep the page from being pulled up past its end; pulling down at the top (to refresh) still works.
    static func clampBottom(_ scroll: UIScrollView) {
        let bottom = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        if scroll.contentOffset.y > bottom + 0.5 { scroll.contentOffset.y = bottom }
        if scroll.contentOffset.x != 0, scroll.contentSize.width <= scroll.bounds.width + 1 { scroll.contentOffset.x = 0 }
    }

    /// Sign in and open SirisOS (again). Safe to call more than once.
    func load() async {
        state = .loading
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
        webView.load(URLRequest(url: url))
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

    @objc private func pulled(_ control: UIRefreshControl) {
        webView.reload()
        control.endRefreshing()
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
        if type == "gym" {
            onGymChange?()
            replyHandler(nil, nil)
            return
        }
        if type == "work" {  // 0.14.0: Work's timer changed on the page: the Lock Screen follows
            Task { await WorkLiveActivity.shared.refresh() }
            replyHandler(nil, nil)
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        state = .ready
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        if state != .ready { state = .failed(error.localizedDescription) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

/// The web view, for SwiftUI.
struct WebShellView: UIViewRepresentable {
    let shell: WebShell
    func makeUIView(context: Context) -> WKWebView { shell.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
