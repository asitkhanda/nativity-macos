import SwiftUI

extension Color {
    init(hex: Int) { self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}

let rainbow: [Color] = [Color(hex: 0xF0286A), Color(hex: 0xF26A0F), Color(hex: 0x12B76A), Color(hex: 0x0AA5D6), Color(hex: 0x3B6EF5), Color(hex: 0x8A4DFF)]

/// The whole map of India in liquid metal, which leans and shimmers with the phone's tilt.
struct IndiaHero: View {
    var body: some View {
        StateProgress(language: "", progress: 1, states: Array(StateShapes.rings.keys).sorted(), silver: true, borders: true, inset: 14)
    }
}

/// The first letter of each of the 22 languages' alphabets, in one line. Colour washes orbit the letters on a loop.
struct LetterRibbon: View {
    let start: Date
    // Languages that share a script share a first letter, so they are spread out and no two alike sit side by side.
    private static let letters = ["अ", "అ", "அ", "अ", "ا", "অ", "अ", "અ", "ಅ", "अ", "অ", "ଅ", "अ", "അ", "ا", "अ", "ਅ", "ꯑ", "अ", "ا", "ᱚ", "अ"]
    private static let line = letters.joined(separator: "\u{2009}")

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            ZStack {
                // A soft base so every letter always has some colour, then the washes travelling round over it.
                Color.white.opacity(0.35)
                ForEach(0..<rainbow.count, id: \.self) { i in
                    let a = t * (0.55 + 0.08 * Double(i)) + Double(i) * 1.05
                    Circle().fill(rainbow[i]).frame(width: 140, height: 140).blur(radius: 24)
                        .offset(x: cos(a) * 150, y: sin(a * 1.3) * 16)
                }
            }
            .frame(height: 58)
            .mask {
                Text(Self.line)
                    .font(.system(size: 28, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.2)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Faint drifting names of the 22 languages across the top half of the screen. Grey, so they stay in the background.
struct FloatingWords: View {
    let start: Date
    let height: CGFloat
    private let columns = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            GeometryReader { geo in
                let langs = Array(Languages.all.filter { $0.sarvam != nil }.prefix(22))
                let rows = Int((Double(langs.count) / Double(columns)).rounded(.up))
                ZStack {
                    ForEach(Array(langs.enumerated()), id: \.offset) { i, l in
                        let row = i / columns, col = i % columns
                        // Every other row is shifted half a column, and each word is nudged a little, so it reads as scattered.
                        let stagger = row % 2 == 0 ? 0.0 : 0.5
                        let fx = (Double(col) + 0.5 + stagger * 0.5 - 0.25 + 0.12 * sin(Double(i) * 2.3)) / Double(columns)
                        let fy = (Double(row) + 0.5 + 0.18 * cos(Double(i) * 1.7)) / Double(rows)
                        // Split into small typed steps: one long expression is too slow for some compilers to type-check.
                        let size: CGFloat = 16 + CGFloat((i * 5) % 9)
                        let alpha: Double = 0.12 + 0.16 * Double((i * 7) % 5) / 4
                        let w: CGFloat = geo.size.width
                        let baseX: CGFloat = min(w * 0.9, max(w * 0.1, w * CGFloat(fx)))
                        let swayX: Double = 10 * sin(t / (1.2 + Double(i % 5) * 0.35) + Double(i))
                        let swayY: Double = 12 * cos(t / (1.4 + Double(i % 4) * 0.4) + Double(i) * 2)
                        let px: CGFloat = baseX + CGFloat(swayX)
                        let py: CGFloat = height * CGFloat(fy) + CGFloat(swayY)
                        Text(l.native)
                            .font(.system(size: size, weight: .medium))
                            .foregroundStyle(Color(white: 0.72))
                            .opacity(alpha)
                            .position(x: px, y: py)
                    }
                }
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
