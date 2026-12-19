import SwiftUI

/// Liquid Glass (0.16.0), as in SETSTRA 0.48: Apple's glass on iOS 26 for SirisOS's own surfaces (the glass card, the
/// pill buttons, the live workout pill), and the frosted look it replaces before that. `#if compiler(>=6.2)` keeps it
/// building with an older Xcode. The Watch keeps its own look.
extension View {
    /// Glass behind this view, in a shape: tinted for a primary control, interactive for something you press.
    @ViewBuilder
    public func glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(SirisGlass.liquid(tint: tint, interactive: interactive), in: shape)
        } else {
            sirisFrosted(in: shape, tint: tint)
        }
        #else
        sirisFrosted(in: shape, tint: tint)
        #endif
    }

    /// Glass in a capsule.
    public func glass(tint: Color? = nil, interactive: Bool = false) -> some View {
        glass(in: Capsule(), tint: tint, interactive: interactive)
    }

    /// The look before Liquid Glass: SirisOS's dark frosted fill with its cyan rim, or a solid tint for a primary control.
    @ViewBuilder
    func sirisFrosted<S: Shape>(in shape: S, tint: Color?) -> some View {
        if let tint {
            background(shape.fill(tint))
        } else {
            background {
                shape.fill(Siris.glassFill)
                    #if os(iOS)
                    .background(.ultraThinMaterial, in: shape)
                    #endif
            }
            .overlay(shape.stroke(LinearGradient(colors: [Siris.rimHigh, Siris.rimLow], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
    }
}

/// Whether this phone draws Apple's Liquid Glass (iOS 26 with a new enough Xcode), for the touches that differ.
public enum SirisGlass {
    public static var isLiquid: Bool {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }

    #if os(iOS) && compiler(>=6.2)
    @available(iOS 26.0, *)
    static func liquid(tint: Color?, interactive: Bool) -> Glass {
        // Untinted glass gets a little of SirisOS's dark blue, so light text stays readable over the web view's light.
        var g = Glass.regular.tint(tint ?? Siris.glassFill.opacity(0.45))
        if interactive { g = g.interactive() }
        return g
    }
    #endif
}

/// Glass shapes side by side blend into each other as they move, on iOS 26.
public struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
