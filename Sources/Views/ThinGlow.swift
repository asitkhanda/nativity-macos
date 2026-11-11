import SwiftUI
import VoiceGlowKit

/// The thin gradient visualizer: Voice Glow (MIT, Libraries.dev), a slim colour gradient along the screen's bottom edge that
/// rises with the voice. It is fed the app's own smoothed level instead of its microphone meter, so the one microphone the
/// app already holds stays the only one.
struct ThinGlow: View {
    let level: () -> Double
    let active: Bool
    /// The radius of the screen's corners, which the glow follows along the edge.
    var cornerRadius: Double = 48

    var body: some View {
        VoiceGlow(type: .mobile, levelProvider: level, active: active, cornerRadius: cornerRadius) {
            Color.clear
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}
