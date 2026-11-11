import SwiftUI

/// A colour as 0 to 255 channels, so the glow can mix colours cheaply while it draws.
struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF)
        g = Double((hex >> 8) & 0xFF)
        b = Double(hex & 0xFF)
    }

    private init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func color(_ a: Double = 1) -> Color { Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a) }

    /// `t` of the way from this colour to `o`.
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    func lighter(_ t: Double) -> RGB { mix(RGB(r: 255, g: 255, b: 255), t) }
    /// How bright the colour looks, 0 (black) to 1 (white).
    var luma: Double { 0.2126 * pow(r / 255, 2.2) + 0.7152 * pow(g / 255, 2.2) + 0.0722 * pow(b / 255, 2.2) }
    func darker(_ t: Double) -> RGB { mix(RGB(r: 0, g: 0, b: 0), t) }
}

/// The colour sets for the voice glow. Each theme has a base colour, which holds still along the edge of the screen, and
/// four more that drift through the soft part of the glow. The sets come from the design file.
enum GlowTheme: String, Codable, CaseIterable, Identifiable {
    case blue, green, yellow, orange, red, berry

    var id: String { rawValue }
    static let standard = GlowTheme.blue

    var name: String { rawValue.capitalized }

    var base: RGB {
        switch self {
        case .blue: RGB(0x0652DD)
        case .green: RGB(0x10AC84)
        case .yellow: RGB(0xFFD32A)
        case .orange: RGB(0xFF793F)
        case .red: RGB(0xFF5252)
        case .berry: RGB(0xB33771)
        }
    }

    var accents: [RGB] {
        switch self {
        case .blue: [RGB(0x1E3799), RGB(0x3867D6), RGB(0x3742FA), RGB(0xA55EEA)]
        case .green: [RGB(0x00B894), RGB(0x2ED573), RGB(0x3AE374), RGB(0x0ABDE3)]
        case .yellow: [RGB(0xFFF200), RGB(0xF1C40F), RGB(0xFFB142), RGB(0xFF7F50)]
        case .orange: [RGB(0xE58E26), RGB(0xFA8231), RGB(0xE15F41), RGB(0xFF5E8A)]
        case .red: [RGB(0xD63031), RGB(0xEB2F06), RGB(0xE84118), RGB(0xFF9F43)]
        case .berry: [RGB(0x6F1E51), RGB(0xD980FA), RGB(0xD6A2E8), RGB(0xE66767)]
        }
    }

    /// The colours the streaks are actually drawn in. Every theme follows the same rule so they all behave alike: each streak
    /// colour must differ from the base by enough brightness to stand out of it, and none may be so pale that it vanishes
    /// against a white page. Colours that are too close to the base are lightened (or, on a light base such as Yellow,
    /// deepened toward amber) until they are clear of it.
    var flares: [RGB] {
        let b = base
        let gap = 0.14
        return accents.map { a in
            var c = a
            if isLight {
                // A light base: deepen towards amber, so the streaks read against both the base and the page.
                c = c.mix(RGB(0xE08A00), 0.55)
                var k = 0.0
                while b.luma - c.luma < gap && k < 0.6 { k += 0.05; c = a.mix(RGB(0xE08A00), 0.55).darker(k) }
            } else {
                var k = 0.0
                while abs(c.luma - b.luma) < gap && k < 0.7 { k += 0.05; c = a.lighter(k) }
            }
            return c
        }
    }

    /// True where the glow is bright enough that white controls on it would be hard to read.
    var isLight: Bool { self == .yellow }

    /// The colour of the mic's bars and icons drawn over the glow.
    var ink: Color { isLight ? Color(white: 0.08) : .white }

    var swatch: Color { base.color() }
}
