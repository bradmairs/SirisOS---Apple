import SwiftUI
import UIKit
import SirisKit

/// 0.30.0: SirisOS's top buttons in Apple's Liquid Glass, over the page, where the page keeps their place: the menu by
/// itself on the left, the others sharing one piece of glass on the right, as iOS 26 groups a toolbar's buttons.
/// Only on iOS 26 (`WebShell.nativeTabs`); SirisOS keeps its own buttons before that.
struct GlassTopBar: View {
    @ObservedObject var web: WebShell
    private let size: CGFloat = 40

    var body: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 0) {
                if !web.top.leading.isEmpty { group(web.top.leading) }
                Spacer(minLength: 0).allowsHitTesting(false)
                if !web.top.trailing.isEmpty { group(web.top.trailing) }
            }
        }
        .padding(.horizontal, max(CGFloat(web.top.side) - 1, 0))
        .padding(.top, max(CGFloat(web.top.middle) - size / 2, 0))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .opacity(web.top.showing ? 1 : 0)
        .allowsHitTesting(web.top.showing)
        .accessibilityHidden(!web.top.showing)
        .animation(.easeOut(duration: 0.15), value: web.top.showing)
        .environment(\.colorScheme, .dark)
    }

    private func group(_ buttons: [WebTopButton]) -> some View {
        HStack(spacing: 0) {
            ForEach(buttons) { button in
                Button { web.tapTop(button.id) } label: {
                    Image(systemName: Self.symbol(button.symbol))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(button.label)
            }
        }
        .glass(interactive: true)
    }

    private static func symbol(_ name: String) -> String {
        UIImage(systemName: name) != nil ? name : "circle"
    }
}
