import SwiftUI
import UIKit
import SirisKit

/// 0.17.1: SirisOS's tabs in Apple's own tab bar, as SETSTRA has it: a `TabView`, so iOS 26 draws its Liquid Glass bar
/// with the real lens (the drop of glass that magnifies as you drag along the bar), filled icons on the tab you're on,
/// and the bar's own animations. 0.17.0 drew a look-alike, which didn't look like iOS.
///
/// SirisOS is one web page, so every tab shows the same web view: it moves into whichever tab is open (`WebHost`), and
/// a tap tells the page to open that screen. The page sends the tabs and which one you're on (SirisOS 12.47).
struct SirisOSTabs: View {
    @ObservedObject var web: WebShell
    @State private var selected = ""

    var body: some View {
        TabView(selection: choice) {
            ForEach(web.tabs.tabs) { tab in
                WebHost(shell: web, active: selected == tab.to)
                    .ignoresSafeArea()
                    .tag(tab.to)
                    .tabItem { Self.label(tab) }
                    // Out of the way in a workout and under the page's sheets, dialogs and menu.
                    .toolbar(web.tabs.hidden ? .hidden : .visible, for: .tabBar)
            }
        }
        .tint(Siris.accent)
        .onAppear(perform: follow)
        .onChange(of: web.tabs) { _, _ in follow() }
    }

    /// A tap on a tab opens it in the page; on the tab you're already on, the page goes back to the top.
    private var choice: Binding<String> {
        Binding(get: { selected }, set: { to in
            selected = to
            web.tap(to)
        })
    }

    /// The bar follows the page: a screen opened from a link or the menu moves it too.
    private func follow() {
        let now = web.tabs
        if now.tabs.indices.contains(now.active) {
            selected = now.tabs[now.active].to
        } else if !now.tabs.contains(where: { $0.to == selected }), let first = now.tabs.first {
            selected = first.to
        }
    }

    /// 0.29.2: SirisAI's tab has its own mark, the Siris star, in its own colours as on SirisOS's web bar. Every other tab
    /// keeps the symbol the page chose.
    @ViewBuilder static func label(_ tab: WebTab) -> some View {
        if tab.isSirisAI {
            Label { Text(tab.label) } icon: { Image("SirisStar").renderingMode(.original) }
        } else {
            Label(tab.label, systemImage: symbol(tab.symbol))
        }
    }

    /// The page's symbol if this iOS has it, else a grid (an unknown name would draw nothing).
    static func symbol(_ name: String) -> String {
        UIImage(systemName: name) != nil ? name : WebTabs.fallbackSymbol
    }
}

/// The web view, for SwiftUI. 0.17.1: inside a holder, so the one web view can move between the tabs (and to and from
/// the screen without tabs) without SwiftUI taking it out from under the tab it's in.
struct WebHost: UIViewRepresentable {
    let shell: WebShell
    var active = true

    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.backgroundColor = .black
        return holder
    }

    func updateUIView(_ holder: UIView, context: Context) {
        let web = shell.webView
        guard active, web.superview !== holder else { return }
        web.removeFromSuperview()
        web.frame = holder.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(web)
    }
}
