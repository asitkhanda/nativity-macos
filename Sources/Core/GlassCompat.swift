import SwiftUI

/// Debug builds started with `-legacyglass` draw the macOS 15 look, to check it on a newer Mac.
enum GlassCompat {
    #if DEBUG
    static let forceLegacy = ProcessInfo.processInfo.arguments.contains("-legacyglass")
    #else
    static let forceLegacy = false
    #endif
}

/// Liquid Glass on macOS 26, and a frosted material that looks close to it on macOS 15.
///
/// Views write `.nvGlassEffect(.regular.tint(...).interactive(), in: shape)` exactly as they would with Apple's API. On macOS 26 it is
/// Apple's glass; before that it is a material filled into the same shape, with the tint laid over it and a hairline edge.
struct NvGlass {
    fileprivate enum Base { case regular, clear }
    fileprivate var base: Base
    fileprivate var tintColor: Color?
    fileprivate var isInteractive = false

    static var regular: NvGlass { NvGlass(base: .regular) }
    static var clear: NvGlass { NvGlass(base: .clear) }
    func tint(_ color: Color?) -> NvGlass { var g = self; g.tintColor = color; return g }
    func interactive(_ on: Bool = true) -> NvGlass { var g = self; g.isInteractive = on; return g }

    @available(macOS 26.0, iOS 26.0, *)
    fileprivate var glass: Glass {
        var g: Glass = base == .clear ? .clear : .regular
        if let tintColor { g = g.tint(tintColor) }
        if isInteractive { g = g.interactive() }
        return g
    }
}

extension View {
    @ViewBuilder
    func nvGlassEffect<S: Shape>(_ glass: NvGlass = .regular, in shape: S) -> some View {
        if #available(macOS 26.0, iOS 26.0, *), !GlassCompat.forceLegacy {
            glassEffect(glass.glass, in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(glass.base == .clear ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial))
                    if let tint = glass.tintColor { shape.fill(tint) }
                    shape.stroke(.white.opacity(0.14), lineWidth: 0.5)
                }
            }
        }
    }

    func nvGlassEffect(_ glass: NvGlass = .regular) -> some View { nvGlassEffect(glass, in: Capsule()) }

    /// The softer scroll edge of macOS 26; earlier systems keep their usual edge.
    @ViewBuilder
    func nvSoftScrollEdge(for edges: Edge.Set) -> some View {
        if #available(macOS 26.0, iOS 26.0, *), !GlassCompat.forceLegacy { scrollEdgeEffectStyle(.soft, for: edges) } else { self }
    }

    /// Apple's glass button on macOS 26, a bordered button before that.
    @ViewBuilder
    func nvSystemGlassButton() -> some View {
        if #available(macOS 26.0, iOS 26.0, *), !GlassCompat.forceLegacy { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}

/// Groups glass shapes so they blend into each other on macOS 26. Before that it simply lays its content out.
struct NvGlassContainer<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content
    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }
    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *), !GlassCompat.forceLegacy {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
