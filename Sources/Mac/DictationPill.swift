import SwiftUI
import BeamKit

/// Bars that follow the voice, drawn in the colours of the chosen theme.
struct VoiceBars: View {
    let level: () -> Double
    let theme: GlowTheme
    var active = true
    var count = 22
    var height: CGFloat = 26

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let l = active ? level() : 0
            HStack(spacing: 3) {
                ForEach(0..<count, id: \.self) { i in
                    let wave = 0.5 + 0.5 * sin(t * 7 + Double(i) * 0.75) * cos(t * 3.1 + Double(i) * 0.31)
                    let edge = 1 - abs(Double(i) / Double(count - 1) - 0.5) * 1.1
                    let h = 4 + (height - 4) * min(1, (0.07 + l * 1.25) * (0.35 + 0.65 * wave) * edge)
                    Capsule()
                        .fill(LinearGradient(colors: [theme.accents[3].color(), theme.accents[2].color()], startPoint: .top, endPoint: .bottom))
                        .frame(width: 3, height: h)
                }
            }
            .frame(height: height)
        }
    }
}

/// The small floating capsule that shows while you dictate: the voice, the words as they come, and what to do next.
struct DictationPill: View {
    let controller: DictationController
    let settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The size of the floating window. It is only as big as the pill, so that while the close button can be clicked the window
    /// does not block clicks on the app behind it; with the live words showing it needs room for them above the pill.
    static func panelSize(liveText: Bool) -> NSSize {
        liveText ? NSSize(width: 460, height: 220) : NSSize(width: 420, height: 96)
    }

    var body: some View {
        let phase = controller.phase
        let tr = controller.transcriber
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            if case .listening = phase, settings.dictation.liveText, !(tr.text + tr.partial).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(caption(tr))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.nvInk)
                    .lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: 420)
                    .nvGlassEffect(.regular, in: .rect(cornerRadius: 20))
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
            capsule(phase, level: tr.level)
                .padding(.bottom, 34)
        }
        .frame(width: Self.panelSize(liveText: settings.dictation.liveText).width,
               height: Self.panelSize(liveText: settings.dictation.liveText).height, alignment: .bottom)
        .animation(.smooth(duration: 0.25), value: phase)
        .environment(settings)
        .preferredColorScheme(.dark)
    }

    private func caption(_ tr: Transcriber) -> String {
        let full = (tr.text + tr.partial).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        // Only the end of it, so the newest words are always the ones showing.
        return full.count > 90 ? "…" + full.suffix(88) : full
    }

    @ViewBuilder
    private func capsule(_ phase: DictationController.Phase, level: Double) -> some View {
        HStack(spacing: 12) {
            orb(phase, level: level)
            switch phase {
            case .starting:
                label("Getting ready…")
            case .listening(let locked):
                label(hint(locked: locked))
                if locked { closeButton }
            case .finishing:
                ProgressView().controlSize(.small)
                label("Writing…")
            case .done(let message):
                label(message)
            case .failed(let message):
                label(message, danger: true)
            case .idle:
                EmptyView()
            }
        }
        .padding(.leading, 8).padding(.trailing, isLocked(phase) ? 8 : 18).frame(height: 52)
        // Back to front: the black fill, the Liquid Glass, then the voice, and the words and orb above it all.
        // A solid black capsule with a fine light edge. It was Liquid Glass over black, but glass samples whatever is behind the pill
        // every frame, and over a playing video that cost the main thread seconds at a time.
        .background(Capsule().fill(Color(red: 0.05, green: 0.05, blue: 0.07)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        // A beam runs round the edge while you are speaking, and goes out when you stop. It follows no waveform.
        .overlay { SpeakingBeam(level: { debugLevel ?? controller.transcriber.level }, listening: isListening(phase)) }
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
    }

    /// the environment variable NV_PILL_LEVEL=0.7 holds the voice at a level, to look at the glow without speaking.
    private var debugLevel: Double? {
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["NV_PILL_LEVEL"] { return Double(v) }
        #endif
        return nil
    }

    /// The round button that throws the dictation away. It only exists in hands-free, when the window can be clicked.
    private var closeButton: some View {
        Button { controller.cancel() } label: {
            Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.white.opacity(0.92))
                .frame(width: 36, height: 36).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .nvGlassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Cancel dictation")
    }

    private func isLocked(_ p: DictationController.Phase) -> Bool { if case .listening(true) = p { true } else { false } }

    private func orb(_ phase: DictationController.Phase, level: Double) -> some View {
        let tint: Color = { if case .failed = phase { return Color.nvDanger }; return Color(red: 0x06 / 255, green: 0x52 / 255, blue: 0xDD / 255) }()
        return ZStack {
            Circle().fill(tint.gradient).frame(width: 36, height: 36)
                .scaleEffect(1 + (isListening(phase) ? level * 0.22 : 0))
                .animation(.smooth(duration: 0.1), value: level)
            Image(systemName: icon(phase)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                .contentTransition(.symbolEffect(.replace))
        }
    }

    private func label(_ text: String, danger: Bool = false) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(danger ? Color.nvDangerText : Color.white.opacity(0.92))
            .lineLimit(1).fixedSize()
    }

    private func isListening(_ p: DictationController.Phase) -> Bool { if case .listening = p { true } else { false } }

    private func icon(_ p: DictationController.Phase) -> String {
        switch p {
        case .done: "checkmark"
        case .failed: "exclamationmark"
        case .finishing: "ellipsis"
        default: "mic.fill"
        }
    }

    private func hint(locked: Bool) -> String {
        let key = settings.dictation.trigger.short
        if locked { return "Press \(key) to finish" }
        return "Release \(key) to type"
    }
}


/// The Dither look, or nothing (for measuring what it costs).
private struct DitherIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.layerEffect(ShaderLibrary.nvDither(.float(2), .float(1.6)), maxSampleOffset: .zero) } else { content }
    }
}


/// The glow that wakes along the pill's inner edge only while the person is speaking: a breathing, multicoloured Beam with nothing
/// spinning, so it reads as a voice and not as loading. It brightens with how loud the voice is. Speech is told from the microphone
/// level, held for half a second so the glow does not flicker between words.
private struct SpeakingBeam: View {
    let level: () -> Double
    let listening: Bool
    @State private var speaking = false
    @State private var strength = 1.4

    private static let size: BeamSize = .pulseInner

    var body: some View {
        BorderBeam(size: Self.size, colorVariant: .colorful, theme: .dark, active: listening && speaking, borderRadius: 26, strength: strength) { Color.clear }
            .allowsHitTesting(false)
            .task(id: listening) {
                var lastLoud = Date.distantPast
                while !Task.isCancelled, listening {
                    let l = level()
                    if l > 0.1 { lastLoud = Date(); if !speaking { speaking = true } }
                    else if speaking, Date().timeIntervalSince(lastLoud) > 0.5 { speaking = false }
                    // Brighter with a louder voice, in coarse steps so it is not redrawn for tiny changes.
                    let target = 1.4 + (min(1, l * 2.5) * 4).rounded() / 4 * 1.1
                    if abs(target - strength) > 0.2 { strength = target }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                speaking = false
            }
    }
}
