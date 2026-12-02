import SwiftUI

/// A Hugeicons icon (stroke rounded, MIT licence, hugeicons.com) drawn as a vector, in the colour and size it is given.
struct HugeIconShape: Shape {
    let paths: [(path: String, filled: Bool)]
    var filledParts = false

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        var result = Path()
        for item in paths where item.filled == filledParts {
            result.addPath(Self.parse(item.path).applying(CGAffineTransform(scaleX: scale, y: scale)))
        }
        return result
    }

    nonisolated(unsafe) private static var cache: [String: Path] = [:]

    /// Reads the generated path text: M, L, C, Q and Z, with absolute numbers.
    private static func parse(_ text: String) -> Path {
        if let known = cache[text] { return known }
        var p = Path()
        let parts = text.split(separator: " ")
        var i = 0
        func number() -> CGFloat { defer { i += 1 }; return CGFloat(Double(parts[i]) ?? 0) }
        func point() -> CGPoint { let x = number(); let y = number(); return CGPoint(x: x, y: y) }
        while i < parts.count {
            let command = parts[i]; i += 1
            switch command {
            case "M": p.move(to: point())
            case "L": p.addLine(to: point())
            case "C": let a = point(), b = point(), c = point(); p.addCurve(to: c, control1: a, control2: b)
            case "Q": let a = point(), b = point(); p.addQuadCurve(to: b, control: a)
            case "Z": p.closeSubpath()
            default: break
            }
        }
        cache[text] = p
        return p
    }
}

/// One icon. Give it the SF Symbol name an icon used to have and it draws the Hugeicons one for it; a name with no match falls back to
/// the SF Symbol, so nothing is ever missing.
struct NvIcon: View {
    let name: String
    var size: CGFloat = 17

    /// SF Symbol name to Hugeicons key (see HugeIconData).
    private static let match: [String: String] = [
        "waveform": "waveform", "ai.model": "model", "mic": "mic", "mic.fill": "mic", "globe": "globe",
        "circle.lefthalf.filled": "contrast", "flask": "flask", "info.circle": "info", "doc.text": "license", "clock": "clock",
        "text.alignleft": "transcribe", "person.2.wave.2": "group", "person.2.wave.2.fill": "group", "command": "command",
        "hand.tap": "tap", "textformat": "textformat", "sparkles": "sparkles", "text.bubble": "bubble", "doc.on.clipboard": "clipboard",
        "doc.on.doc": "copy", "speaker.wave.1": "volumelow", "speaker.wave.2": "volumehigh", "speaker.slash": "volumemute",
        "timer": "timer", "calendar": "calendar", "bell": "bell", "gearshape": "settings", "slider.horizontal.3": "sliders",
        "trash": "trash", "space": "space", "return": "enter", "magnifyingglass": "search", "arrow.clockwise": "refresh",
        "exclamationmark.triangle": "alert", "power": "power", "record.circle": "record", "stop.fill": "stop",
        "checkmark.circle": "check", "sidebar.left": "sidebar", "sidebar.open": "sidebar.open", "sidebar.closed": "sidebar.closed",
        "chart.bar": "insights",
    ]

    var body: some View {
        if let key = Self.match[name], let paths = HugeIconData.all[key] {
            let stroke = max(1, size / 24 * 1.5)
            ZStack {
                HugeIconShape(paths: paths).stroke(style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                HugeIconShape(paths: paths, filledParts: true).fill()
            }
            .frame(width: size, height: size)
        } else {
            Image(systemName: name).font(.nv(size: size * 0.88, weight: .medium)).frame(width: size, height: size)
        }
    }
}
