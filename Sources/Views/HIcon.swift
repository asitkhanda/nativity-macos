import SwiftUI

/// A stroke-rounded Hugeicon drawn from its template image (`hi-<name>`), the same icon the phone's Transcribe screen uses. It is
/// tinted by the active theme, deepened where the theme is a light one (Yellow), so it reads on glass in light and dark.
struct HIcon: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.kubaiActive) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let name: String
    var size: CGFloat = 32
    var active = false
    /// Plain ink instead of the theme colour, for an icon on glass where a theme colour would not show well.
    var neutral = false
    /// An explicit colour, for an icon over a glowing orb.
    var ink: Color?

    private var wanted: Bool { active || pressed }

    /// Per-icon optical scale, so wide and dense icons weigh the same as tall and airy ones.
    private var opticalScale: CGFloat {
        switch name {
        case "savedList", "keyboard": 0.94
        case "mic", "micOff": 1.08
        default: 1.0
        }
    }

    private var tint: Color {
        if let ink { return ink }
        if neutral { return .nvInk }
        return settings.accent
    }

    var body: some View {
        Image("hi-\(name)")
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .foregroundStyle(tint)
            .padding(size * 0.1)
            .frame(width: size, height: size)
            .scaleEffect((wanted ? 1.08 : 1.0) * opticalScale)
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.35), value: wanted)
            .accessibilityHidden(true)
    }
}
