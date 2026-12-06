import SwiftUI

/// SirisOS's look in SwiftUI (0.4.0), from the web app's `glass/glass.css` (dark): black under deep blue light, glass
/// cards with a cyan rim, cyan for what you act on, mint for done.
public enum Siris {
    public static let accent = Color(hex: 0x5FD3FF)
    public static let accentStrong = Color(hex: 0x26A9E0)
    public static let accentInk = Color(hex: 0x03121C)
    public static let mint = Color(hex: 0x8AF5C8)  // --accent-2 and --good
    public static let warning = Color(hex: 0xFFB547)
    public static let critical = Color(hex: 0xFF6B6B)
    public static let brain = Color(hex: 0x9B72F7)
    public static let ink = Color(hex: 0xE4F3FC)
    public static let ink2 = Color(red: 220 / 255, green: 238 / 255, blue: 250 / 255).opacity(0.74)
    public static let ink3 = Color(hex: 0x7C93A6)
    public static let glassFill = Color(red: 8 / 255, green: 14 / 255, blue: 20 / 255).opacity(0.62)
    public static let rimHigh = Color(red: 120 / 255, green: 215 / 255, blue: 1).opacity(0.42)
    public static let rimLow = Color(red: 96 / 255, green: 200 / 255, blue: 1).opacity(0.05)
    public static let hairline = Color(red: 96 / 255, green: 200 / 255, blue: 1).opacity(0.14)
    public static let wall1 = Color(hex: 0x0B3A5C)
    public static let wall2 = Color(hex: 0x1586B8)
    public static let wall3 = Color(hex: 0x071B2C)
    public static let wall4 = Color(hex: 0x0D5770)

    /// The wallpaper: pools of blue light on black.
    public static var wallpaper: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [wall2.opacity(0.55), .clear], center: .topLeading, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [wall4.opacity(0.6), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 460)
            RadialGradient(colors: [wall1.opacity(0.7), .clear], center: .center, startRadius: 0, endRadius: 520)
            LinearGradient(colors: [.clear, wall3.opacity(0.8)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    /// The Watch's background: one pool of blue light at the top (the Watch is black around its screen).
    public static func glow(_ tint: Color = wall2) -> LinearGradient {
        LinearGradient(colors: [tint.opacity(0.55), wall3.opacity(0.4), .black], startPoint: .top, endPoint: .bottom)
    }

    /// Heart-rate zone colours, by share of a maximum heart rate.
    public static func zone(_ bpm: Double, max: Double = 190) -> Color {
        switch bpm / max {
        case ..<0.6: return accent
        case ..<0.7: return mint
        case ..<0.8: return warning
        default: return critical
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A glass card: frosted dark fill, a cyan rim lit from the top, soft shadow.
public struct GlassCard: ViewModifier {
    let radius: CGFloat
    let padding: CGFloat

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Siris.glassFill)
                    #if os(iOS)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                    #endif
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Siris.rimHigh, Siris.rimLow], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
    }
}

extension View {
    /// SirisOS's glass card. 26 is `--r-lg`; the Watch uses smaller.
    public func glassCard(radius: CGFloat = 26, padding: CGFloat = 16) -> some View {
        modifier(GlassCard(radius: radius, padding: padding))
    }
}

/// The filled pill button (`.button--primary`): cyan, dark ink.
public struct SirisButtonStyle: ButtonStyle {
    let tint: Color
    public init(tint: Color = Siris.accent) { self.tint = tint }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Siris.accentInk)
            .padding(.vertical, 10)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(tint))
            .shadow(color: tint.opacity(0.45), radius: configuration.isPressed ? 4 : 12)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
