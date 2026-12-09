import SwiftUI

/// The picture on the empty Experimental page: a lab flask (the same one as the sidebar's icon) with glowing liquid, bubbles floating up
/// out of its neck, and a few sparkles. Drawn in code so it is sharp at any size and follows light and dark. It moves gently, and holds
/// still when Reduce Motion is on.
struct FlaskArt: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 1.2 : ctx.date.timeIntervalSince(start)
            Canvas { gc, size in draw(&gc, size: size, t: t) }
        }
        .frame(width: 300, height: 300)
        .accessibilityHidden(true)
    }

    private static let blue = Color(hex: 0x3B6EF5), cyan = Color(hex: 0x0AA5D6), violet = Color(hex: 0x8A4DFF)
    private static let sparkleColors = [violet, cyan, Color(hex: 0xF0286A), Color(hex: 0x12B76A), Color(hex: 0xF26A0F)]

    /// The glass of the flask: a neck, shoulders that flare out, and a round-cornered base. Drawn in a 300 by 300 space.
    private func glass() -> Path {
        let cx = 150.0
        var p = Path()
        p.move(to: CGPoint(x: cx - 26, y: 64))
        p.addLine(to: CGPoint(x: cx - 26, y: 128))
        p.addCurve(to: CGPoint(x: cx - 92, y: 226), control1: CGPoint(x: cx - 26, y: 164), control2: CGPoint(x: cx - 92, y: 190))
        p.addQuadCurve(to: CGPoint(x: cx - 64, y: 254), control: CGPoint(x: cx - 92, y: 254))
        p.addLine(to: CGPoint(x: cx + 64, y: 254))
        p.addQuadCurve(to: CGPoint(x: cx + 92, y: 226), control: CGPoint(x: cx + 92, y: 254))
        p.addCurve(to: CGPoint(x: cx + 26, y: 128), control1: CGPoint(x: cx + 92, y: 190), control2: CGPoint(x: cx + 26, y: 164))
        p.addLine(to: CGPoint(x: cx + 26, y: 64))
        p.closeSubpath()
        return p
    }

    private func star(at c: CGPoint, radius r: Double) -> Path {
        var p = Path()
        for i in 0..<8 {
            let a = Double(i) * .pi / 4 - .pi / 2
            let rad = i.isMultiple(of: 2) ? r : r * 0.27
            let pt = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }

    private func draw(_ gc: inout GraphicsContext, size: CGSize, t: Double) {
        let cx = 150.0, dark = scheme == .dark
        let ink = dark ? Color.white.opacity(0.85) : Color(hex: 0x1B1B2A).opacity(0.88)
        let shape = glass()

        // A soft glow behind everything, and the flask's shadow on the ground.
        gc.fill(Path(ellipseIn: CGRect(x: 20, y: 40, width: 260, height: 240)),
                with: .radialGradient(Gradient(colors: [Self.blue.opacity(dark ? 0.32 : 0.22), Self.violet.opacity(0.0)]), center: CGPoint(x: cx, y: 170), startRadius: 0, endRadius: 135))
        gc.drawLayer { l in
            l.addFilter(.blur(radius: 7))
            l.fill(Path(ellipseIn: CGRect(x: cx - 98, y: 252, width: 196, height: 18)), with: .color(.black.opacity(dark ? 0.35 : 0.12)))
        }

        // The glass, a little see-through.
        gc.fill(shape, with: .color(dark ? Color.white.opacity(0.07) : Color.white.opacity(0.62)))

        // The liquid, clipped to the glass, with a surface that rocks.
        gc.drawLayer { l in
            l.clip(to: shape)
            func wave(_ phase: Double, _ amp: Double, _ base: Double) -> Path {
                var w = Path()
                w.move(to: CGPoint(x: cx - 110, y: 270))
                var x = cx - 110
                while x <= cx + 110 { w.addLine(to: CGPoint(x: x, y: base + sin(x / 17 + phase) * amp)); x += 4 }
                w.addLine(to: CGPoint(x: cx + 110, y: 270))
                w.closeSubpath()
                return w
            }
            let g = GraphicsContext.Shading.linearGradient(Gradient(colors: [Self.cyan, Self.blue, Self.violet]), startPoint: CGPoint(x: cx - 90, y: 170), endPoint: CGPoint(x: cx + 90, y: 262))
            l.fill(wave(t * 1.4 + 2, 3.5, 176), with: .color(Self.cyan.opacity(0.55)))
            l.fill(wave(t * 1.7, 4, 182), with: g)
            // light caught in the liquid
            l.fill(Path(ellipseIn: CGRect(x: cx - 62, y: 214, width: 34, height: 12)), with: .color(.white.opacity(0.28)))
        }

        // A glint down the left of the glass, then the outline and the lip of the neck.
        var glint = Path(); glint.move(to: CGPoint(x: cx - 78, y: 214)); glint.addQuadCurve(to: CGPoint(x: cx - 60, y: 166), control: CGPoint(x: cx - 80, y: 186))
        gc.stroke(glint, with: .color(.white.opacity(dark ? 0.35 : 0.8)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        gc.stroke(shape, with: .color(ink), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
        gc.stroke(Path(roundedRect: CGRect(x: cx - 36, y: 52, width: 72, height: 14), cornerRadius: 7), with: .color(ink), style: StrokeStyle(lineWidth: 4.5, lineJoin: .round))

        // Bubbles rise out of the liquid, drift through the neck and fade above it.
        for i in 0..<8 {
            let k = Double(i), speed = 0.07 + k * 0.011, phase = k * 0.137 + k * k * 0.01
            let u = (t * speed + phase).truncatingRemainder(dividingBy: 1)
            let y = 236 - u * 214
            let spread = y > 150 ? 26.0 : 8.0
            let x = cx + sin(t * 1.3 + k * 2.1) * spread * (0.4 + 0.6 * (k.truncatingRemainder(dividingBy: 3) / 2))
            let r = 3.5 + (k.truncatingRemainder(dividingBy: 3)) * 2.4
            let alpha = u < 0.82 ? 1.0 : max(0, (1 - u) / 0.18)
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            gc.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.55 * alpha)))
            gc.stroke(Path(ellipseIn: rect), with: .color((y > 176 ? Color.white : Self.blue).opacity(0.9 * alpha)), lineWidth: 1.8)
        }

        // Sparkles that twinkle at their own pace.
        let spots: [(Double, Double, Double)] = [(54, 78, 13), (250, 96, 10), (238, 206, 15), (62, 196, 9), (206, 38, 11), (96, 36, 7)]
        for (i, s) in spots.enumerated() {
            let tw = 0.55 + 0.45 * sin(t * 2.0 + Double(i) * 1.7)
            gc.fill(star(at: CGPoint(x: s.0, y: s.1), radius: s.2 * (0.7 + 0.3 * tw)), with: .color(Self.sparkleColors[i % Self.sparkleColors.count].opacity(0.45 + 0.55 * tw)))
        }
    }
}
