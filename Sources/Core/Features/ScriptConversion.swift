import Foundation

/// Changes a transcript from one script to another (for example Odia letters to Roman letters, or Bengali to Devanagari).
///
/// Apple's built-in transforms cover nine Indian scripts and quietly return the text unchanged for Ol Chiki, Meetei Mayek and
/// Chakma, and for Perso-Arabic to Devanagari. A converter that does nothing but looks as if it worked is worse than none, so
/// every result says plainly what happened, and "the output equals the input" is never reported as success.
enum ScriptConversion {
    enum Target: String, Codable, CaseIterable { case latin, devanagari }

    enum Outcome: Equatable {
        /// Converted. The text is in the target script.
        case converted
        /// Converted, but some letters stayed in the source script, or the result is a technical romanisation.
        case partial(String)
        /// Nothing was changed, and why.
        case unavailable(Reason)
    }

    enum Reason: String, Codable {
        case noLetters           // nothing to convert
        case alreadyTarget       // the text is already in the target script
        case scriptNotSupported  // Apple's transforms do not know this script
        case noEffect            // the transform ran but returned the text unchanged
    }

    struct Result: Equatable {
        let text: String
        let outcome: Outcome
        var succeeded: Bool { if case .converted = outcome { true } else if case .partial = outcome { true } else { false } }
    }

    /// Source scripts Apple's transforms were measured to convert, per target. Measured on iOS in the test harness (Nov 2026).
    private static let toLatin: Set<Script> = [.devanagari, .bengali, .gurmukhi, .gujarati, .odia, .tamil, .telugu, .kannada, .malayalam, .perso_arabic]
    private static let toDevanagari: Set<Script> = [.bengali, .gurmukhi, .gujarati, .odia, .tamil, .telugu, .kannada, .malayalam]

    static func canConvert(from source: Script, to target: Target) -> Bool {
        switch target {
        case .latin: toLatin.contains(source)
        case .devanagari: toDevanagari.contains(source)
        }
    }

    static func convert(_ text: String, to target: Target) -> Result {
        guard let source = Script.dominant(text) else { return Result(text: text, outcome: .unavailable(.noLetters)) }
        let targetScript: Script = target == .latin ? .latin : .devanagari
        if source == targetScript { return Result(text: text, outcome: .unavailable(.alreadyTarget)) }
        guard canConvert(from: source, to: target) else { return Result(text: text, outcome: .unavailable(.scriptNotSupported)) }

        let transform = target == .latin ? "Any-Latin" : "Any-Devanagari"
        guard let out = text.applyingTransform(StringTransform(transform), reverse: false), out != text else {
            return Result(text: text, outcome: .unavailable(.noEffect))
        }
        // Letters that stayed in the source script mean the conversion was only partly done.
        let left = Script.histogram(out).first { $0.script == source }?.count ?? 0
        if left > 0 { return Result(text: out, outcome: .partial("\(left) letters could not be converted")) }
        // Arabic-script text becomes a technical romanisation, readable but not everyday spelling.
        if source == .perso_arabic { return Result(text: out, outcome: .partial("Romanised from Perso-Arabic; spellings are technical")) }
        return Result(text: out, outcome: .converted)
    }
}
