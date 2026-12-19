import SwiftUI
import UIKit
import SirisKit

/// 0.17.0: SirisOS's tab bar, drawn by the app in Liquid Glass on iOS 26 (step 2 of Liquid Glass; SirisOS 12.47).
///
/// The page says which tabs to show; this draws them where SirisOS's own bar sat (the screen's width less 16 pt each
/// side, 14 pt above the home indicator, 68 pt high), so the page's spacing still fits. Like iOS's own bar: a lens sits
/// on the tab you're on, slides to the one you tap, and follows your finger if you drag along the bar; let go to open.
struct GlassTabBar: View {
    let tabs: WebTabs
    let onTap: (String) -> Void

    /// Where the finger is along the bar while dragging, or nil.
    @State private var dragX: CGFloat?
    @State private var over = -1
    private static let inset: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let count = tabs.tabs.count
            let inner = max(1, geo.size.width - 2 * Self.inset)
            let slot = inner / CGFloat(max(count, 1))
            let shown = dragX == nil ? tabs.active : over
            ZStack(alignment: .leading) {
                if shown >= 0 {
                    lens(dragging: dragX != nil)
                        .frame(width: slot, height: geo.size.height - 2 * Self.inset)
                        .offset(x: Self.inset + lensX(slot: slot, count: count, shown: shown))
                        .animation(dragX == nil ? .spring(response: 0.45, dampingFraction: 0.72) : .interactiveSpring(response: 0.18), value: lensX(slot: slot, count: count, shown: shown))
                        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: dragX == nil)
                }
                HStack(spacing: 0) {
                    ForEach(Array(tabs.tabs.enumerated()), id: \.element.id) { i, tab in
                        item(tab, on: i == shown, lifted: dragX != nil && i == over)
                            .frame(width: slot)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(tab.badge.map { "\(tab.label): \($0)" } ?? tab.label)
                            .accessibilityAddTraits(i == tabs.active ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { onTap(tab.to) }
                    }
                }
                .padding(.horizontal, Self.inset)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .contentShape(Capsule())
            .gesture(drag(inner: inner, count: count))
        }
        .frame(height: 68)
        .glass(in: Capsule(), interactive: true)
        .shadow(color: .black.opacity(SirisGlass.isLiquid ? 0 : 0.5), radius: 14, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Main")
    }

    private func lensX(slot: CGFloat, count: Int, shown: Int) -> CGFloat {
        guard let x = dragX, count > 0 else { return CGFloat(shown) * slot }
        return min(CGFloat(count - 1) * slot, max(0, x - slot / 2))
    }

    /// The bubble on the tab you're on: SirisOS's cyan, a bigger, clearer drop while you drag.
    private func lens(dragging: Bool) -> some View {
        Capsule()
            .fill(dragging ? Color.white.opacity(0.08) : Siris.accent.opacity(0.14))
            .overlay(Capsule().stroke(LinearGradient(colors: [Color.white.opacity(dragging ? 0.5 : 0.3), Siris.accent.opacity(0.06)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Siris.accent.opacity(0.2), radius: dragging ? 14 : 9)
            .scaleEffect(dragging ? CGSize(width: 1.28, height: 1.22) : CGSize(width: 1, height: 1))
    }

    private func item(_ tab: WebTab, on: Bool, lifted: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: Self.symbol(tab.symbol))
                .font(.system(size: 20, weight: .semibold))
                .frame(height: 24)
                .overlay(alignment: .topTrailing) {
                    if tab.badge != nil {
                        Circle().fill(Siris.accent).frame(width: 8, height: 8).offset(x: 5, y: -2)
                    }
                }
                .scaleEffect(lifted ? 1.15 : 1)
            Text(tab.label)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(on ? Siris.accent : Siris.ink2)
        .shadow(color: on ? Siris.accent.opacity(0.45) : .clear, radius: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 2)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: lifted)
        .animation(.easeOut(duration: 0.2), value: on)
    }

    /// A tap opens the tab under it; past 8 pt it's a drag, and the lens follows the finger until you let go.
    private func drag(inner: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let x = value.location.x - Self.inset
                if dragX == nil, abs(value.translation.width) < 8 { return }
                dragX = x
                let now = WebTabs.index(at: Double(x), width: Double(inner), count: count)
                if now != over {
                    over = now
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
            .onEnded { value in
                let x = value.location.x - Self.inset
                let at = WebTabs.index(at: Double(x), width: Double(inner), count: count)
                dragX = nil
                over = -1
                guard tabs.tabs.indices.contains(at) else { return }
                onTap(tabs.tabs[at].to)
            }
    }

    /// The page's symbol if this iOS has it, else a grid (an unknown name would draw nothing).
    static func symbol(_ name: String) -> String {
        UIImage(systemName: name) != nil ? name : WebTabs.fallbackSymbol
    }
}
