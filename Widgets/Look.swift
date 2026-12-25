import SwiftUI
import WidgetKit
import SirisKit

// 0.25.0: the Home Screen widgets' two looks. Blue glass is SirisOS's own; Bold black is black, heavy slanted white
// figures, hard edges and one accent, as in SETSTRA's. The widgets take their colours, figures and glows from here, so
// every one of them changes with the choice in Settings. The Live Activities don't: they keep SirisOS's colours.

enum Look {
    /// Read once for each time the widgets are drawn (the Keychain is slow to ask for every colour).
    private(set) static var style = WidgetStyleStore.load()
    static func refresh() { style = WidgetStyleStore.load() }
    static var bold: Bool { style == .bold }

    private static func pick(_ glass: Color, _ hex: UInt32) -> Color {
        guard bold else { return glass }
        return Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static var accent: Color { Siris.accent }
    static var accentStrong: Color { pick(Siris.accentStrong, 0x5FD3FF) }
    static var accentInk: Color { pick(Siris.accentInk, 0x000000) }
    static var mint: Color { pick(Siris.mint, 0xFFFFFF) }
    static var warning: Color { pick(Siris.warning, 0xFF9E45) }
    static var critical: Color { Siris.critical }
    static var brain: Color { pick(Siris.brain, 0xA6ADB3) }
    static var ink: Color { pick(Siris.ink, 0xFFFFFF) }
    static var ink2: Color { pick(Siris.ink2, 0xC9CED2) }
    static var ink3: Color { pick(Siris.ink3, 0x8A8F94) }
    static var glassFill: Color { pick(Siris.glassFill, 0x121415) }
    static var rimHigh: Color { pick(Siris.rimHigh, 0x3A3F43) }
    static var rimLow: Color { pick(Siris.rimLow, 0x1D2022) }
    static var hairline: Color { pick(Siris.hairline, 0x1D2022) }

    /// A figure: rounded, or heavy and slanted.
    static func figure(_ size: CGFloat) -> Font {
        bold ? .system(size: size, weight: .heavy).italic() : .system(size: size, weight: .bold, design: .rounded)
    }

    /// A pill: round, or square-cut.
    static var pill: AnyShape { bold ? AnyShape(Slant(lean: 0.2)) : AnyShape(Capsule()) }
    /// A dot: round, or a leaning block.
    static var dot: AnyShape { bold ? AnyShape(Slant(lean: 0.3)) : AnyShape(Circle()) }
}

extension View {
    /// A glow, in Blue glass only.
    func glow(color: Color, radius: CGFloat) -> some View { shadow(color: Look.bold ? .clear : color, radius: Look.bold ? 0 : radius) }
}

/// A block leaning to the right.
struct Slant: Shape {
    /// How far the top leans over, as a share of the height; never more than half the width.
    var lean = 0.32

    func path(in r: CGRect) -> Path {
        let d = min(r.height * lean, r.width / 2)
        return Path { p in
            p.move(to: CGPoint(x: r.minX + d, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - d, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

/// A bar in leaning pieces, the last filled one lit.
struct BoldBar: View {
    let fraction: Double
    var pieces = 14
    var height: CGFloat = 13
    var tint: Color = Look.accent

    var body: some View {
        let n = SegmentBar.filled(fraction, of: pieces)
        HStack(spacing: pieces > 8 ? 2 : 3) {
            ForEach(0..<max(pieces, 0), id: \.self) { i in
                Slant().fill(i < n - 1 ? Look.ink : i == n - 1 ? tint : Look.hairline)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
