import SwiftUI

/// The app's animated icons, from Kubai Icons (https://icons.kubai.design, MIT licence, Soft variant), coloured by the theme.
///
/// Each icon has two poses, rest and hover, and moves between them in 460 ms on the original easing curve. The poses come
/// from Kubai's own code and are stored as one strip of 13 frames per icon and theme (config/make-icons.py makes them). The
/// view shows the frame nearest to the current point of the motion, so a press, a tap or a switch can drive it in either
/// direction, and a motion that is interrupted turns back from where it is.
enum KubaiIcon: String {
    case service, language, layout, appearance, theme, visualizer, textSize, experimental, saveTranscripts
    case translation, summary, languageHints, speakers, savedList, myLanguage, settings, trash, micOff, mic
    case about, support, tipCoffee, tipMeal, tipRide, tipPhone, tipAI, tipLego
}

/// The frames of one icon in one theme, cut from its strip once and kept.
private enum KubaiFrames {
    static let count = 13
    nonisolated(unsafe) private static var cache: [String: [PlatformImage]] = [:]

    static func frames(_ icon: KubaiIcon, colour: String) -> [PlatformImage] {
        let name = "ki-\(icon.rawValue)-\(colour)"
        if let hit = cache[name] { return hit }
        var out: [PlatformImage] = []
        if let (cg, scale) = PlatformImage.strip(named: name) {
            let w = cg.width / count
            for i in 0..<count {
                if let cut = cg.cropping(to: CGRect(x: i * w, y: 0, width: w, height: cg.height)) {
                    out.append(PlatformImage.make(cut, scale: scale))
                }
            }
        }
        cache[name] = out
        return out
    }
}

/// Kubai's motion: 460 ms on cubic-bezier(0.22, 1, 0.36, 1).
private enum KubaiMotion {
    static let duration = 0.46

    /// The same cubic Bezier solve as the original, so the movement feels the same.
    static func ease(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let (x1, y1, x2, y2) = (0.22, 1.0, 0.36, 1.0)
        let cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
        let cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
        var t = x
        for _ in 0..<8 {
            let e = ((ax * t + bx) * t + cx) * t - x
            if abs(e) < 1e-5 { break }
            let d = (3 * ax * t + 2 * bx) * t + cx
            if abs(d) < 1e-6 { break }
            t -= e / d
        }
        return ((ay * t + by) * t + cy) * t
    }
}

extension EnvironmentValues {
    /// True while the control around an icon is pressed, so the icon moves to its hover pose.
    @Entry var kubaiActive = false
}

/// A button style that shows no chrome of its own and tells the icons inside that the button is pressed.
struct KubaiPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.kubaiActive, configuration.isPressed)
    }
}

/// One animated icon. `active` holds it in its hover pose (a switch that is on, a selected row); a press on the button around
/// it does the same while it lasts. `size` is the whole square, shadow margin included, so the drawing itself is a little smaller.
struct KIcon: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.kubaiActive) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let icon: KubaiIcon
    var size: CGFloat = 32
    var active = false
    /// For an icon on plain glass, where a theme colour would not show well: black on light, white on dark. Only some icons have it.
    var neutral = false

    @State private var progress = 0.0          // 0 rest, 1 hover
    @State private var motion: Task<Void, Never>?

    private var wanted: Bool { active || pressed }

    var body: some View {
        let frames = KubaiFrames.frames(icon, colour: neutral ? (scheme == .dark ? "inkLight" : "inkDark") : settings.theme.rawValue)
        Group {
            if frames.isEmpty {
                Color.clear
            } else {
                Image(platform: frames[min(frames.count - 1, max(0, Int((progress * Double(frames.count - 1)).rounded())))])
                    .resizable().interpolation(.high).scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear { progress = wanted ? 1 : 0 }
        #if DEBUG
        // `-iconloop` plays every icon out and back again and again, to look at the motion.
        .task {
            guard CommandLine.arguments.contains("-iconloop") else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.2)); move(to: 1)
                try? await Task.sleep(for: .seconds(1.2)); move(to: 0)
            }
        }
        #endif
        .onChange(of: wanted) { _, now in move(to: now ? 1 : 0) }
    }

    /// Carries the icon to a pose from wherever it is now.
    private func move(to target: Double) {
        motion?.cancel()
        if reduceMotion { progress = target; return }
        let from = progress, start = Date()
        motion = Task { @MainActor in
            while !Task.isCancelled {
                let k = min(1, Date().timeIntervalSince(start) / KubaiMotion.duration)
                progress = from + (target - from) * KubaiMotion.ease(k)
                if k >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}
