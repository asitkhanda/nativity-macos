import BeamKit
import QuartzCore
import SwiftUI

// MARK: - The glow

/// Everything drawn behind the controls: the voice glow.
///
/// The glow is light, not paint. It sits along the bottom of the screen (or, on a tablet held sideways, in a panel at one side)
/// and is built from four soft layers, all translucent so the page shows through:
///
/// * The base: the theme's deepest colour, strongest at the screen edge and fading out upward. It is never a solid band.
/// * The wash: three or four huge pools of the theme's other colours that drift slowly sideways, so the hues sit in broad regions.
/// * The core: a bright, slightly whitened light low in the middle, behind the mic, that swells with the voice.
/// * The rays: a handful of wide, faint rays whose heights follow the voice. The middle ray is the newest moment, and the
///   older moments spread out to the sides, so the rise and fall of the speech can be seen.
///
/// In dark mode the layers add up like real light; in light mode they are pastel tints laid over the page. A faint grain on
/// top keeps the smooth gradients from showing steps.
///
/// It arrives the way Siri's and Gemini's glows do. As `p` goes 0 to 1 the colour creeps in from the two sides and rises up
/// from the bottom edge, easing in and then settling; reversed, it eases back out the same way. At rest the mic is a soft
/// coloured orb, which turns into the wave pill while the glow arrives.
struct StageGlow: View, Animatable {
    var p: Double
    let trace: VoiceTrace
    let theme: GlowTheme
    /// Debug only: play a made-up voice, to check the visuals without a microphone.
    var simulate = false
    /// True when the glow fills a tall side panel rather than a strip along the bottom: the wave then runs down the inner edge.
    var vertical = false
    /// In a side panel, whether the wave is on the left edge (the panel is on the right of the screen).
    var waveLeading = true
    let glowH: CGFloat
    /// Distance from the top of the glow to the orb's centre.
    let oy: CGFloat
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { p }
        set { p = newValue }
    }

    var body: some View {
        // Full speed only while the colour is moving in or out; once it settles, half the frames are plenty for soft blurred colour.
        TimelineView(.animation(minimumInterval: p > 0.001 && p < 0.999 ? 1.0 / 60 : 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let now = CACurrentMediaTime()
            let _ = simulateIfNeeded(now)
            GeometryReader { geo in
                let w = geo.size.width
                content(w: w, t: t, now: now)
            }
        }
        .frame(height: glowH)
        .allowsHitTesting(false)
    }

    private func simulateIfNeeded(_ now: Double) {
        #if DEBUG
        if simulate { trace.simulate(at: now) }
        #endif
    }

    // MARK: Colours

    /// The theme's four soft colours, mixed so that neighbours blend and the whole set slowly turns.
    private func drift(_ t: Double, _ phase: Double) -> RGB {
        let a = theme.flares
        let x = (t * 0.07 + phase).truncatingRemainder(dividingBy: 4)
        let i = Int(x) % 4, f = x - floor(x)
        let k = f * f * (3 - 2 * f)
        return a[i].mix(a[(i + 1) % 4], k)
    }

    // MARK: Drawing

    private func content(w: CGFloat, t: Double, now: Double) -> some View {
        // Drawn on a background thread, so the work of painting never holds up the main thread that feeds the microphone to the speech model.
        let dark = scheme == .dark
        return Canvas(rendersAsynchronously: true) { c, size in
            let W = Double(w), H = Double(glowH)
            // The strip is drawn as if it were along the bottom, L long and D deep, with the wave at y = 0 and the base colour at y = D.
            // A side panel is the same drawing turned on its side.
            let L = vertical ? H : W, D = vertical ? W : H
            // The glow comes in from the sides and up from the bottom: the sides arrive first and the middle follows, while the
            // whole strip rises into place. Both ease in at the start and settle at the end, and run backwards on the way out.
            let e = Motion.inOut3(Motion.clamp01((p - 0.04) / 0.96))
            if e > 0.002 {
                // One shared curve hands the colour over: as the orb's own colour fades out, the glow's base colour fades in underneath it,
                // so the button never sits on bare page. The sides get a small head start.
                let side = Motion.ss(e, 0.0, 0.5), middle = Motion.ss(e, 0.12, 0.62)
                let foot = vertical ? min(D - 20, D * 0.5 + 64) : min(D - 12, Double(oy) + 30)
                c.drawLayer { l in
                    if vertical {
                        l.concatenate(CGAffineTransform(a: 0, b: 1, c: waveLeading ? 1 : -1, d: 0, tx: waveLeading ? 0 : W, ty: 0))
                    }
                    l.clipToLayer { m in
                        m.fill(Path(CGRect(x: -40, y: -40, width: L + 80, height: D + 80)), with: .linearGradient(
                            Gradient(stops: [
                                .init(color: .white.opacity(side), location: 0), .init(color: .white.opacity(middle), location: 0.5), .init(color: .white.opacity(side), location: 1),
                            ]),
                            startPoint: .zero, endPoint: CGPoint(x: L, y: 0)))
                    }
                    l.translateBy(x: 0, y: (1 - Motion.ss(e, 0.0, 0.6)) * (D - foot + 70))
                    strip(&l, L: L, D: D, t: t, now: now, dark: dark)
                }
            }

            // The orb's own liquid, while it is at rest. It fades as the colour pours out into the strip.
            let resting = 1 - Motion.ss(Motion.inOut3(Motion.clamp01((p - 0.04) / 0.96)), 0.12, 0.62)
            if resting > 0.01 { orb(&c, w: W, t: t, resting: resting) }
        }
    }

    /// The theme's colour for a pitch: low voices lean to the first of the four colours, high voices to the last.
    private func pitchColour(_ pitch: Double, _ offset: Double) -> RGB {
        let a = theme.accents
        let x = max(0, min(2.999, (0.5 + 0.5 * pitch) * 3 + offset))
        let i = Int(x), f = x - Double(i)
        return a[i].mix(a[i + 1], f * f * (3 - 2 * f))
    }

    /// How high a ray reaches, 0 to 1, for the voice `age` seconds ago: loudness gives it light, and a higher pitch lifts it.
    private func lift(age: Double, now: Double) -> Double {
        let r = trace.reading(age: age, now: now)
        let voiced = Motion.ss(r.energy, 0.06, 0.3)
        return max(0, min(1, r.energy * 1.3 * (0.6 + 0.4 * r.pitch * voiced)))
    }

    /// True to draw the glow's soft light with the Metal shader; `-oldglow` (debug) brings back the layered Canvas drawing, to compare.
    private static let useShader: Bool = {
        #if DEBUG
        return !CommandLine.arguments.contains("-oldglow")
        #else
        return true
        #endif
    }()

    private func rgb3(_ c: RGB) -> [Float] { [Float(c.r / 255), Float(c.g / 255), Float(c.b / 255)] }

    /// The same glow as `strip`, but airy: a light, translucent base, and every theme colour given room to show. The pools and
    /// rays are worked out here from the voice and handed to the GPU, which paints the whole strip in one pass.
    private func shaderStrip(_ c: inout GraphicsContext, L: Double, D: Double, t: Double, now: Double, dark: Bool) {
        let b = theme.base
        let voice = trace.reading(age: 0, now: now).energy
        let focus = vertical ? min(0.95, max(0.05, Double(oy) / L)) : 0.5
        let area = Path(CGRect(x: -80, y: -40, width: L + 160, height: D + 80))

        // The wash: one pool for each of the four colours, answering slightly different moments of the voice.
        var pools: [Float] = []
        for k in 0..<4 {
            let bloom = lift(age: Double([2, 0, 1, 3][k]) * 0.35, now: now)
            let strength = (dark ? 0.62 : 0.5) * (0.5 + 0.8 * bloom) + (dark ? 0.08 : 0.06) * voice
            let f = (Double(k) + 0.5) / 4
            let x = L * (f + 0.07 * sin(t * 0.13 + Double(k) * 1.9))
            let y = D * (0.9 + 0.04 * sin(t * 0.17 + Double(k) * 2.3))
            pools += [Float(x), Float(y), Float(L * 0.3), Float(D * 0.66)] + rgb3(theme.accents[k]) + [Float(strength)]
        }

        // The rays: the middle one is now; older moments spread to the sides.
        var rays: [Float] = []
        let n = max(5, min(9, Int(L / 62)))
        for i in 0..<n {
            let f = (Double(i) + 0.5) / Double(n)
            let age = abs(f - focus) / max(focus, 1 - focus) * 1.4
            let flick = 0.9 + 0.1 * sin(t * 2.1 + Double(i) * 1.7)
            let idle = 0.28 + 0.05 * sin(t * 0.7 + Double(i) * 1.3)
            let h = D * min(0.96, idle + 0.78 * lift(age: age, now: now) * flick)
            let x = L * f + L * 0.02 * sin(t * 0.3 + Double(i))
            let width = L / Double(n) * (vertical ? 1.15 : 0.9)
            let moment = trace.reading(age: age, now: now)
            let strength = lift(age: age, now: now)
            let col = b.mix(pitchColour(moment.pitch, (f - 0.5) * 0.6), 0.45 + 0.55 * strength)
            let tip = col.lighter(dark ? 0.22 : 0.12)
            let a = (dark ? 0.5 : 0.36) + (dark ? 0.3 : 0.22) * strength
            rays += [Float(x), Float(h), Float(width)] + rgb3(col) + rgb3(tip) + [Float(a)]
        }

        // The core.
        let coreR = D * (0.62 + 0.28 * voice)
        let hot = b.lighter(dark ? 0.72 : 0.6)
        let now0 = trace.reading(age: 0, now: now)
        let glow = pitchColour(now0.pitch, 0).mix(b, 0.35 - 0.25 * voice).lighter(0.15)
        let hotA = (dark ? 0.6 : 0.45) * (0.75 + 0.25 * voice), glowA = dark ? 0.32 : 0.26

        let shader = ShaderLibrary.glowStrip(
            .float2(L, D), .float(dark ? 1 : 0), .float3(Float(b.r / 255), Float(b.g / 255), Float(b.b / 255)), .float(dark ? 0.5 : 0.42),
            .floatArray(pools), .floatArray(rays),
            .float4(Float(L * focus), Float(D * 1.02), Float(coreR * 1.7), Float(coreR)),
            .float4(Float(hot.r / 255), Float(hot.g / 255), Float(hot.b / 255), Float(hotA)),
            .float4(Float(glow.r / 255), Float(glow.g / 255), Float(glow.b / 255), Float(glowA)),
            .float(dark ? 0.05 : 0.04))
        c.fill(area, with: .shader(shader))
    }

    private func strip(_ c: inout GraphicsContext, L: Double, D: Double, t: Double, now: Double, dark: Bool) {
        if Self.useShader { shaderStrip(&c, L: L, D: D, t: t, now: now, dark: dark); return }
        let b = theme.base
        let voice = trace.reading(age: 0, now: now).energy
        // Where the mic is along the strip: the middle of a phone's bottom edge, or near the bottom of a tablet's side panel.
        // The bright core sits there, and the newest moment of the voice rises there, with older moments spreading away from it.
        let focus = vertical ? min(0.95, max(0.05, Double(oy) / L)) : 0.5
        let area = Path(CGRect(x: -80, y: -40, width: L + 160, height: D + 80))

        c.drawLayer { l in
            // The base: the deepest colour, strongest at the edge and fading out over the whole height, eased so there is no line.
            let edge = dark ? 0.92 : 0.82
            let fade: [(Double, Double)] = [(0, 0), (0.25, 0.04), (0.45, 0.14), (0.62, 0.34), (0.78, 0.6), (0.9, 0.82), (1, 1)]
            l.fill(area, with: .linearGradient(
                Gradient(stops: fade.map { .init(color: b.color(edge * $0.1), location: $0.0) }),
                startPoint: CGPoint(x: 0, y: D * 0.02), endPoint: CGPoint(x: 0, y: D)))

            // The wash: a few huge pools of colour, low down, drifting sideways. In the dark they add up like light.
            l.drawLayer { w in
                w.addFilter(.blur(radius: 26))
                // Each of the four colours has its own pool. At rest they are dim and the base leads; as the voice rises they
                // bloom one by one, each answering a slightly different moment, so the colours come up with the speech.
                for k in 0..<4 {
                    let bloom = lift(age: Double([2, 0, 1, 3][k]) * 0.35, now: now)
                    let strength = (dark ? 0.62 : 0.52) * (0.45 + 0.85 * bloom) + (dark ? 0.08 : 0.06) * voice
                    let f = (Double(k) + 0.5) / 4
                    let x = L * (f + 0.07 * sin(t * 0.13 + Double(k) * 1.9))
                    let y = D * (0.9 + 0.04 * sin(t * 0.17 + Double(k) * 2.3))
                    let rx = L * 0.34, ry = D * 0.72
                    let col = theme.accents[k]
                    w.drawLayer { pool in
                        pool.translateBy(x: x, y: y)
                        pool.scaleBy(x: 1, y: ry / rx)
                        pool.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)), with: .radialGradient(
                            Gradient(stops: [.init(color: col.color(strength), location: 0), .init(color: col.color(strength * 0.5), location: 0.45), .init(color: col.color(0), location: 1)]),
                            center: .zero, startRadius: 0, endRadius: rx))
                    }
                }
            }

            // The rays: a handful of wide, faint rays. The middle one is now; older moments spread to the sides.
            l.drawLayer { r in
                // In a tall side panel the rays are spread far apart, so they are wider and softer there and run together.
                r.addFilter(.blur(radius: vertical ? 22 : 12))
                let n = max(5, min(9, Int(L / 62)))
                for i in 0..<n {
                    let f = (Double(i) + 0.5) / Double(n)
                    let age = abs(f - focus) / max(focus, 1 - focus) * 1.4
                    let flick = 0.9 + 0.1 * sin(t * 2.1 + Double(i) * 1.7)
                    let idle = 0.28 + 0.05 * sin(t * 0.7 + Double(i) * 1.3)
                    let h = D * min(0.96, idle + 0.78 * lift(age: age, now: now) * flick)
                    let x = L * f + L * 0.02 * sin(t * 0.3 + Double(i))
                    let width = L / Double(n) * (vertical ? 1.15 : 0.72)
                    // The ray's colour follows the pitch of its moment, and it saturates out of the base as that moment gets louder.
                    let moment = trace.reading(age: age, now: now)
                    let strength = lift(age: age, now: now)
                    let col = b.mix(pitchColour(moment.pitch, (f - 0.5) * 0.6), 0.35 + 0.65 * strength)
                    let tip = col.lighter(dark ? 0.22 : 0.12)
                    let a = (dark ? 0.62 : 0.42) + (dark ? 0.3 : 0.22) * strength
                    r.fill(Path(roundedRect: CGRect(x: x - width / 2, y: D - h, width: width, height: h + 40), cornerRadius: width / 2),
                           with: .linearGradient(
                            Gradient(stops: [
                                .init(color: tip.color(0), location: 0), .init(color: tip.color(a), location: 0.22),
                                .init(color: col.color(a * 0.7), location: 0.6), .init(color: col.color(0), location: 1),
                            ]),
                            startPoint: CGPoint(x: 0, y: D - h), endPoint: CGPoint(x: 0, y: D + 40)))
                }
            }

            // The core: a bright light low in the middle, behind the mic, that swells with the voice.
            let coreR = D * (0.62 + 0.28 * voice)
            let hot = b.lighter(dark ? 0.72 : 0.6)
            let now0 = trace.reading(age: 0, now: now)
            let glow = pitchColour(now0.pitch, 0).mix(b, 0.35 - 0.25 * voice).lighter(0.15)
            // Drawn as a circle squashed into a wide oval, with the gradient reaching exactly to its edge, so it has no outline.
            l.drawLayer { core in
                if dark { core.blendMode = .plusLighter }
                let rx = coreR * 1.7
                core.translateBy(x: L * focus, y: D * 1.02)
                core.scaleBy(x: 1, y: coreR / rx)
                core.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)), with: .radialGradient(
                    Gradient(stops: [
                        .init(color: hot.color((dark ? 0.75 : 0.6) * (0.75 + 0.25 * voice)), location: 0),
                        .init(color: glow.color(dark ? 0.38 : 0.3), location: 0.4),
                        .init(color: glow.color(0), location: 1),
                    ]),
                    center: .zero, startRadius: 0, endRadius: rx))
            }

            // A faint grain, only where there is colour, so the smooth gradients never show steps.
            l.blendMode = .sourceAtop
            l.opacity = dark ? 0.05 : 0.04
            l.fill(area, with: .tiledImage(Grain.image, origin: .zero, sourceRect: CGRect(x: 0, y: 0, width: 1, height: 1), scale: 0.5))
        }
    }

    /// The mic's liquid body at rest: soft colours that drift around the orb's middle at different speeds, so it never looks still.
    private func orb(_ c: inout GraphicsContext, w: Double, t: Double, resting: Double) {
        let ox = w / 2, oy = Double(self.oy)
        let b = theme.base, a = theme.accents
        // x/y: how far each wanders (points), speed: radians a second, size: radius (points), then the colour.
        let blobs: [(rx: Double, ry: Double, speed: Double, phase: Double, size: Double, color: RGB)] = [
            (24, 16, 0.95, 0.0, 40, a[2]), (20, 24, -0.75, 1.7, 42, a[1]), (26, 14, 1.15, 3.1, 36, b),
            (16, 22, -1.05, 4.6, 34, b.lighter(0.65)), (22, 20, 0.65, 2.3, 32, a[0]),
        ]
        // The liquid lives inside the mic's glass and takes its shape as the orb turns into the wave pill.
        let q = Motion.inOut3(Motion.at(p, 0.05, 0.6))
        let gw = 92 + 32 * q, gh = 92 - 28 * q
        let shape = Path(roundedRect: CGRect(x: ox - gw / 2, y: oy - gh / 2, width: gw, height: gh), cornerRadius: 46 - 18 * q)
        if Self.useShader {
            // The same liquid, painted on the GPU: the body and the five drifting pools in a single pass.
            var pools: [Float] = []
            for blob in blobs {
                let ang = t * blob.speed + blob.phase
                let x = ox + cos(ang) * blob.rx
                let y = oy + sin(ang * 1.31 + blob.phase) * blob.ry
                let r = blob.size * (0.9 + 0.2 * sin(t * 0.8 + blob.phase * 2))
                pools += [Float(x), Float(y), Float(r)] + rgb3(blob.color)
            }
            let stops = [b.lighter(0.55), b.lighter(0.3), b, b.darker(0.12)].flatMap { rgb3($0) }
            let shader = ShaderLibrary.micOrb(
                .float2(ox, oy), .float2(gw / 2, gh / 2), .float(46 - 18 * q), .float(resting), .float(0),
                .floatArray(stops), .floatArray(pools))
            c.fill(shape, with: .shader(shader))
            return
        }
        // A body that is lighter at the top, for the colours to move over.
        c.drawLayer { l in
            l.clip(to: shape)
            l.opacity = resting
            l.fill(
                Path(ellipseIn: CGRect(x: ox - 46, y: oy - 46, width: 92, height: 92)),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: b.lighter(0.55).color(), location: 0), .init(color: b.lighter(0.3).color(), location: 0.36),
                        .init(color: b.color(), location: 0.72), .init(color: b.darker(0.12).color(), location: 1),
                    ]),
                    startPoint: CGPoint(x: ox, y: oy - 46), endPoint: CGPoint(x: ox, y: oy + 46)))
        }
        c.drawLayer { l in
            l.clip(to: shape)
            l.opacity = resting
            for blob in blobs {
                let ang = t * blob.speed + blob.phase
                let x = ox + cos(ang) * blob.rx
                let y = oy + sin(ang * 1.31 + blob.phase) * blob.ry
                // Each blob also breathes in size, so the edges of the colours keep moving into one another.
                let r = blob.size * (0.9 + 0.2 * sin(t * 0.8 + blob.phase * 2))
                l.fill(
                    Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                    with: .radialGradient(Gradient(colors: [blob.color.color(1), blob.color.color(0)]),
                                          center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }
        }
    }
}

// MARK: - The mic

/// The mic's glass and what sits on it. The mic's capsule turns into the middle voice bar and the other bars slide
/// out of it, while the stand fades away; the glass reshapes from an 84 pt orb into a 116 x 56 pill. Reversed, it folds back.
struct MicOrb: View, Animatable {
    var p: Double
    let follower: LevelFollower
    let level: Double
    var simulate = false
    var ink: Color = .white
    /// The thin gradient visualizer's beam inside the resting button: nil for none, otherwise whether it is lit.
    var beam: Bool?
    let action: () -> Void

    var animatableData: Double {
        get { p }
        set { p = newValue }
    }

    static func fakeVoice(_ t: Double) -> Double {
        let phrase = pow(max(0, sin(t * 0.9)) * max(0, sin(t * 0.37 + 1)), 0.5)
        let syl = 0.5 + 0.5 * sin(t * 7)
        return min(1, 0.1 + phrase * (0.3 + 0.7 * syl * syl))
    }

    private let barX: [Double] = [-20, -10, 0, 10, 20]
    private let barRest: [Double] = [14, 22, 30, 22, 14]

    var body: some View {
        let q = Motion.inOut3(Motion.at(p, 0.05, 0.6))
        Button(action: action) {
            // The content is part of the glass's own view, so it is drawn on top of the glass rather than under it.
            Color.clear
                .frame(width: 84 + 32 * q, height: 84 - 28 * q)
                .overlay {
                    content
                        // Part of the glass's own view, like the glyph, so it is drawn over the glass and spreads inside the button.
                        .overlay {
                            if let beam {
                                BorderBeam(size: .md, colorVariant: .colorful, theme: .auto, active: beam, borderRadius: 42) {
                                    Color.clear.frame(width: 84, height: 84)
                                }
                                // The beam is a round ring, so it shows only while the button is a circle: gone as soon as the glass
                                // starts to open into the pill, and back only once it has folded all the way shut.
                                .opacity(1 - Motion.at(p, 0, 0.06))
                                .allowsHitTesting(false)
                            }
                        }
                }
                .macSurface(RoundedRectangle(cornerRadius: 42 - 14 * q))
                .nvGlassEffect(.clear.interactive(), in: .rect(cornerRadius: 42 - 14 * q))
                .frame(width: 116, height: 84)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var content: some View {
        TimelineView(.animation(minimumInterval: p > 0.001 && p < 0.999 ? 1.0 / 60 : 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let lv = follower.step(target: simulate ? MicOrb.fakeVoice(t) : level, now: t)
            Canvas { c, size in
                let m = Motion.inOut3(Motion.at(p, 0, 0.45))
                let live = Motion.out2(Motion.at(p, 0.35, 0.3))
                let cx = size.width / 2, cy = size.height / 2
                // The resting mic is the animated icon laid over this canvas, which fades out as the bars grow in.
                // The bars all grow out of nothing.
                let lvl = max(0.1, lv)
                for i in 0..<5 {
                    let voice = 8 + lvl * 34 * (0.45 + 0.55 * abs(sin(t * 9 + Double(i) * 1.7)))
                    let end = barRest[i] + (voice - barRest[i]) * live
                    let middle = i == 2
                    let w = middle ? 7.5 - 2.5 * m : 5
                    let h = middle ? 15 + (end - 15) * m : end * m
                    let opacity = Motion.clamp01(m * 2.5)
                    if h < 0.5 { continue }
                    let x = cx + barX[i] * m - w / 2
                    let y = cy + (middle ? -3.75 * (1 - m) : 0) - h / 2
                    c.opacity = opacity
                    c.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: w / 2), with: .color(ink))
                }
            }
        }
        .frame(width: 116, height: 84)
        .overlay {
            // Rest: the mic icon. Starting to listen plays its motion while it gives way to the voice bars.
            KIcon(icon: .mic, size: 44, active: p > 0.02, neutral: beam != nil)
                .opacity(1 - Motion.clamp01(Motion.at(p, 0, 0.3)))
                .scaleEffect(1 - 0.25 * Motion.at(p, 0, 0.3))
        }
        .allowsHitTesting(false)
    }
}

/// A small tile of random grey, laid faintly over the glow so its gradients never band.
private enum Grain {
    static let image: Image = {
        let side = 128
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<(side * side) {
            let v = UInt8.random(in: 0...255)
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = 255
        }
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return Image(systemName: "circle") }
        return Image(decorative: cg, scale: 1)
    }()
}
