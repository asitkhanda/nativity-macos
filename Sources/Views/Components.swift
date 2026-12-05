import BeamKit
import SwiftUI

/// Pill button in Liquid Glass. `primary` is glass tinted with the accent; `tint` plain glass; `danger` glass tinted red; `text`
/// has no surface at all, for quiet secondary links.
struct NvButtonStyle: ButtonStyle {
    enum Kind { case primary, tint, danger, text }
    var kind: Kind = .primary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.nv(size: Self.fontSize(kind), weight: kind == .text ? .medium : .semibold))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height(kind))
            .contentShape(.capsule)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
        Group {
            switch kind {
            case .primary: BeamButtonBody(label: label, pressed: configuration.isPressed, enabled: enabled)
            case .tint: label.nvGlassEffect(.regular.interactive(), in: .capsule)
            case .danger: label.nvGlassEffect(.regular.tint(Color.nvDanger).interactive(), in: .capsule)
            case .text:
                label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.smooth(duration: 0.18), value: configuration.isPressed)
            }
        }
        .opacity(enabled ? 1 : 0.45)
    }

    // Roomy on the phone; on the Mac the same size as every other button there.
    #if os(macOS)
    private static func height(_ k: Kind) -> CGFloat { k == .text ? 30 : 36 }
    private static func fontSize(_ k: Kind) -> CGFloat { k == .text ? 13 : 14 }
    #else
    private static func height(_ k: Kind) -> CGFloat { k == .text ? 48 : 56 }
    private static func fontSize(_ k: Kind) -> CGFloat { k == .text ? 16 : 17 }
    #endif

    private var fg: Color {
        switch kind {
        case .primary, .danger: .white
        // Plain ink on glass: the lilac accent text was too faint against the grey glass.
        case .tint: .nvInk
        case .text: .nvMuted
        }
    }
}

/// The primary button: dark glass with Border Beam's light travelling round the inside of its edge. The moment the button is
/// pressed the beam stops where it is and stays still for a moment, so the tap is seen to have registered; then it carries on.
///
/// The beam sits inside the glass's own content, because glass paints over anything laid beside it.
private struct BeamButtonBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let enabled: Bool
    @State private var frozenAt: Double?
    @State private var release: Task<Void, Never>?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        label
            .overlay {
                BorderBeam(size: .pulseInner, colorVariant: .colorful, theme: .auto, active: enabled, borderRadius: 28, strength: 1.5) { Color.clear }
                    .environment(\.beamFrozenTime, frozenAt)
                    .allowsHitTesting(false)
            }
            .nvGlassEffect(.regular.tint(scheme == .dark ? Color.black.opacity(0.4) : Color.accent600.opacity(0.92)).interactive(), in: .capsule)
            .onChange(of: pressed) { _, isPressed in
                guard isPressed else { return }
                frozenAt = Date.timeIntervalSinceReferenceDate
                release?.cancel()
                release = Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    if !Task.isCancelled { frozenAt = nil }
                }
            }
    }
}

extension ButtonStyle where Self == NvButtonStyle {
    static func nv(_ kind: NvButtonStyle.Kind = .primary) -> NvButtonStyle { NvButtonStyle(kind: kind) }
}

struct NvButton: View {
    let title: String
    var kind: NvButtonStyle.Kind = .primary
    let action: () -> Void
    var body: some View {
        Button(title, action: action).buttonStyle(.nv(kind))
    }
}

/// Heading and body used at the top of every onboarding step.
struct StepHeader: View {
    let title: String
    var subtitle: String?
    var center = false
    var body: some View {
        VStack(alignment: center ? .center : .leading, spacing: 12) {
            Text(title).font(.nv(size: 30, weight: .heavy)).tracking(-0.6).multilineTextAlignment(center ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle).font(.nv(size: 17)).foregroundStyle(Color.nvMuted).multilineTextAlignment(center ? .center : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
    }
}

/// Step bars; bars before `step` are full, the current one fills in.
struct StepProgress: View {
    let step: Int
    var total = 4
    @State private var fill = false
    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...total, id: \.self) { n in
                Capsule().fill(Color.nvLine).frame(width: 28, height: 5)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.accent600)
                            .frame(width: n < step ? 28 : (n == step && fill ? 28 : 0))
                    }
                    .clipShape(.capsule)
            }
        }
        .animation(.smooth(duration: 0.6), value: step)
        .onAppear { withAnimation(.smooth(duration: 0.7)) { fill = true } }
        .accessibilityLabel("Step \(step) of \(total)")
    }
}

/// The mic's glass orb with a blue body behind it, used on the onboarding screens.
struct GlassOrb: View {
    var size: CGFloat = 104
    var symbol = "mic.fill"
    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Glow.baseMid, Glow.baseLow, Glow.baseBottom], startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
                .shadow(color: Glow.baseLow.opacity(0.45), radius: size * 0.25, y: size * 0.12)
            Group {
                if symbol == "mic.fill" {
                    KIcon(icon: .mic, size: size * 0.5)
                } else {
                    Image(systemName: symbol)
                        .font(.nv(size: size * 0.38, weight: .medium))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: size, height: size)
            .nvGlassEffect(.regular.tint(.white.opacity(0.08)), in: .circle)
        }
    }
}

/// Slow rings that breathe out from the mic on the permission step.
struct PulseRing: View {
    let size: CGFloat
    let offset: Double
    let color: Color
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = (ctx.date.timeIntervalSinceReferenceDate / 2.4 + offset).truncatingRemainder(dividingBy: 1)
            Circle().stroke(color, lineWidth: 2)
                .frame(width: size, height: size)
                .scaleEffect(1 + 1.1 * t)
                .opacity(0.5 * (1 - t))
        }
    }
}

extension View {
    /// Keeps content to a comfortable reading width and centres it, so it does not stretch across a tablet screen.
    func readableWidth(_ maxWidth: CGFloat = 560) -> some View {
        frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
    }

    /// The surface used for rows and cards.
    func card(radius: CGFloat = 20) -> some View {
        background(Color.nvSurface, in: .rect(cornerRadius: radius))
    }
}

/// The compact button for rows and cards (Allow, Test, Restart): one size and one look wherever a button sits inside a list.
struct NvSmallButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind = .primary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.nv(size: 13, weight: .semibold))
            .foregroundStyle(kind == .primary ? Color.white : Color.nvInk)
            .padding(.horizontal, 16).frame(height: 32).frame(minWidth: 72)
            .background(kind == .primary ? Color.accent600 : Color.nvControl, in: .capsule)
            .overlay(Capsule().strokeBorder(kind == .primary ? Color.clear : Color.nvLine, lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(.capsule)
    }
}

extension ButtonStyle where Self == NvSmallButtonStyle {
    static func nvSmall(_ kind: NvSmallButtonStyle.Kind = .primary) -> NvSmallButtonStyle { NvSmallButtonStyle(kind: kind) }
}

/// Provider badge used across model pickers and API key onboarding.
struct ProviderMark: View {
    let provider: Provider
    var active = false
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle()
                .fill(active ? Color.accent600 : Color.nvTint)
            mark
                .foregroundStyle(active ? Color.white : Color.nvAccentText)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private var mark: some View {
        let fg: Color = active ? .white : Color.nvAccentText
        switch provider {
        case .elevenlabs:
            HStack(spacing: size * 0.11) {
                RoundedRectangle(cornerRadius: size * 0.04)
                    .frame(width: size * 0.11, height: size * 0.42)
                RoundedRectangle(cornerRadius: size * 0.04)
                    .frame(width: size * 0.11, height: size * 0.42)
            }
            .foregroundStyle(fg)
        case .offline:
            Image(systemName: "laptopcomputer")
                .font(.nv(size: size * 0.42, weight: .semibold))
                .foregroundStyle(fg)
        case .sarvam:
            SarvamGlyph()
                .stroke(fg, style: StrokeStyle(lineWidth: max(1.6, size * 0.055), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.50, height: size * 0.50)
        case .chariot:
            ChariotGlyph()
                .stroke(fg, style: StrokeStyle(lineWidth: max(1.6, size * 0.055), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.50, height: size * 0.50)
        }
    }
}

private struct SarvamGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let rad = min(r.width, r.height) * 0.46
        p.addEllipse(in: CGRect(x: c.x - rad * 0.34, y: c.y - rad * 0.34, width: rad * 0.68, height: rad * 0.68))
        for i in 0..<6 {
            let a = Double(i) * .pi / 3
            let p1 = CGPoint(x: c.x + CGFloat(cos(a)) * rad * 0.48, y: c.y + CGFloat(sin(a)) * rad * 0.48)
            let p2 = CGPoint(x: c.x + CGFloat(cos(a)) * rad, y: c.y + CGFloat(sin(a)) * rad)
            p.move(to: p1)
            p.addLine(to: p2)
        }
        return p
    }
}

private struct ChariotGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let rad = min(r.width, r.height) * 0.46
        p.addArc(center: c, radius: rad, startAngle: .degrees(35), endAngle: .degrees(325), clockwise: false)
        p.move(to: CGPoint(x: c.x - rad * 0.25, y: c.y - rad * 0.32))
        p.addLine(to: CGPoint(x: c.x + rad * 0.38, y: c.y))
        p.addLine(to: CGPoint(x: c.x - rad * 0.25, y: c.y + rad * 0.32))
        return p
    }
}
