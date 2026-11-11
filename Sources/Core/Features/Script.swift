import Foundation

/// The writing systems Nativity meets. Used to check that a transcript came out in the expected script and to decide
/// what script conversion can do.
enum Script: String, Codable, CaseIterable {
    case devanagari, bengali, gurmukhi, gujarati, odia, tamil, telugu, kannada, malayalam
    case perso_arabic, latin, olChiki, meeteiMayek, chakma

    /// Unicode blocks, as closed ranges of scalar values.
    var ranges: [ClosedRange<UInt32>] {
        switch self {
        case .devanagari: [0x0900...0x097F, 0xA8E0...0xA8FF]
        case .bengali: [0x0980...0x09FF]
        case .gurmukhi: [0x0A00...0x0A7F]
        case .gujarati: [0x0A80...0x0AFF]
        case .odia: [0x0B00...0x0B7F]
        case .tamil: [0x0B80...0x0BFF]
        case .telugu: [0x0C00...0x0C7F]
        case .kannada: [0x0C80...0x0CFF]
        case .malayalam: [0x0D00...0x0D7F]
        case .perso_arabic: [0x0600...0x06FF, 0x0750...0x077F, 0xFB50...0xFDFF, 0xFE70...0xFEFF]
        case .latin: [0x0041...0x005A, 0x0061...0x007A, 0x00C0...0x024F]
        case .olChiki: [0x1C50...0x1C7F]
        case .meeteiMayek: [0xABC0...0xABFF, 0xAAE0...0xAAFF]
        case .chakma: [0x11100...0x1114F]
        }
    }

    static func of(_ scalar: Unicode.Scalar) -> Script? {
        allCases.first { s in s.ranges.contains { $0.contains(scalar.value) } }
    }

    /// Counts letters per script; digits, spaces and punctuation are ignored. Most frequent first.
    static func histogram(_ text: String) -> [(script: Script, count: Int)] {
        var counts: [Script: Int] = [:]
        for u in text.unicodeScalars { if let s = of(u) { counts[s, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.count > $1.count }
    }

    /// The script most of the text is written in, or nil when it has no letters.
    static func dominant(_ text: String) -> Script? { histogram(text).first?.script }
}
