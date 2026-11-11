import Foundation

/// The features that sit on top of transcription.
enum Feature: String, Codable, CaseIterable {
    case transcription, scriptConversion, speakerLabels, translateToEnglish, highlights, textLanguage

    /// Whether the app contains the feature yet. The registry says what a language *could* support; this says what is built.
    /// Flip a flag when its code ships, and every screen that asks the registry follows.
    var isBuilt: Bool {
        switch self {
        case .transcription, .scriptConversion, .highlights, .translateToEnglish, .textLanguage: true
        // Checked in the test harness, but not yet a step in the recording flow.
        case .speakerLabels: false
        }
    }
}

/// How well a feature can be expected to work for one language.
enum Support: Equatable {
    case works
    /// Usable but with a stated limit.
    case partly(Reason)
    case unavailable(Reason)

    var isUsable: Bool { if case .unavailable = self { false } else { true } }
}

/// Why a feature is limited. Each case has plain wording for the person using the app.
enum Reason: String, Codable {
    case lowAccuracy         // the speech model is weak for this language
    case veryLowAccuracy     // the speech model is very weak
    case unvalidated         // built to work for every language, but not yet checked for this one
    case scriptUnsupported   // Apple's script converter does not know this script
    case noTranslationModel  // no usable translation model for this language
    case dialectViaHindi     // translated by treating the dialect as Hindi
    case notBuilt            // the feature is not in the app yet
    case lightlyChecked      // tried on a few sentences in this language and looked right, no more than that

    /// Plain wording for a screen. Drafts, pending the product owner's approval.
    var message: String {
        switch self {
        case .lowAccuracy: "The offline model is less accurate for this language. Check important words."
        case .veryLowAccuracy: "The offline model often gets this language wrong. Treat the text as a rough guide."
        case .unvalidated: "Works for every language in principle, but has not been checked for this one yet."
        case .scriptUnsupported: "This writing system cannot be converted on this \(Platform.device)."
        case .noTranslationModel: "Translation to English is not available for this language."
        case .dialectViaHindi: "Translated by treating this as Hindi, so it is approximate."
        case .notBuilt: "Coming soon."
        case .lightlyChecked: "Tried on a few sentences and they came out right. Check anything important."
        }
    }
}

/// What each language gets, from the research report "On device Indic speech models multilingual" (Nov 2026). The data here is
/// meant to be replaced as real measurements arrive: change a row, and every screen follows.
enum Capabilities {
    /// Error-rate tier of the best offline speech model: A at or below 20, B 20-30, C 30-45, D 45-65, E above 65.
    /// Measured on public test sets or model cards, not on Nativity's own recordings. Garo's figure is probably optimistic.
    static let accuracyTier: [String: Character] = {
        let groups: [Character: String] = [
            "A": "hi bn te mr kn ml gu pa as en garo",
            "B": "ta ur or ne brx sd mai bhojpuri chhattisgarhi jaipuri khariboli mizo",
            "C": "doi sa ks mni angika awadhi bajjika bundeli khortha kumaoni magadhi malvani marwari rajasthani surgujia thethi",
            "D": "kok sat garhwali halbi haryanvi nagpuri sadri ao chakma idu karbi nagamese tagin sambalpuri tulu",
            "E": "bhili gondi kurukh surjapuri angami chakhesang kokborok nyishi rengma rongmei sumi wancho bearybashe",
        ]
        var out: [String: Character] = [:]
        for (tier, ids) in groups { for id in ids.split(separator: " ") { out[String(id)] = tier } }
        return out
    }()

    /// The languages IndicTrans2 translates to English (the 22 scheduled languages).
    static var hasTranslationModel: Set<String> { Set(Languages.core.map(\.id)) }

    /// Languages whose translations were compared with the reference implementation on test sentences (Nov 2026).
    static let translationChecked: Set<String> = ["hi", "bn", "ta", "te", "or", "mr", "gu", "kn", "ml", "pa", "ur", "as", "ne"]

    /// Hindi-belt dialects the report proposes translating through Hindi, labelled approximate.
    static let dialectsViaHindi: Set<String> = [
        "angika", "awadhi", "bajjika", "bhojpuri", "bundeli", "chhattisgarhi", "garhwali", "haryanvi", "jaipuri", "khariboli",
        "khortha", "kumaoni", "magadhi", "marwari", "nagpuri", "rajasthani", "sadri", "surgujia",
    ]

    /// Scripts the language's transcript is written in, which decides what conversion can do.
    static func script(of language: String) -> Script? {
        // The expected output script, from the same table the test harness checks against.
        scriptByLanguage[language]
    }

    private static let scriptByLanguage: [String: Script] = {
        var t: [String: Script] = [
            "hi": .devanagari, "bn": .bengali, "te": .telugu, "mr": .devanagari, "ta": .tamil, "ur": .perso_arabic, "gu": .gujarati,
            "kn": .kannada, "or": .odia, "ml": .malayalam, "pa": .gurmukhi, "ne": .devanagari, "en": .latin, "as": .bengali,
            "brx": .devanagari, "sd": .devanagari, "mai": .devanagari, "doi": .devanagari, "sa": .devanagari, "kok": .devanagari,
            "ks": .perso_arabic, "mni": .meeteiMayek, "sat": .olChiki, "sambalpuri": .odia, "tulu": .kannada,
        ]
        for id in "angika awadhi bajjika bhili bhojpuri bundeli chhattisgarhi garhwali gondi halbi haryanvi jaipuri khariboli khortha kumaoni kurukh magadhi malvani marwari nagpuri rajasthani sadri surgujia surjapuri".split(separator: " ") { t[String(id)] = .devanagari }
        for id in "angami ao chakhesang chakma garo idu karbi kokborok mizo nagamese nyishi rengma rongmei sumi tagin wancho bearybashe thethi".split(separator: " ") { t[String(id)] = .latin }
        return t
    }()

    static func support(_ feature: Feature, language id: String) -> Support {
        guard feature.isBuilt else { return .unavailable(.notBuilt) }
        switch feature {
        case .transcription:
            switch accuracyTier[id] {
            case "A", "B": return .works
            case "C": return .partly(.lowAccuracy)
            case "D": return .partly(.lowAccuracy)
            default: return .partly(.veryLowAccuracy)
            }
        case .scriptConversion:
            guard let s = script(of: id) else { return .unavailable(.scriptUnsupported) }
            if s == .latin { return .unavailable(.scriptUnsupported) }
            if ScriptConversion.canConvert(from: s, to: .latin) { return s == .perso_arabic ? .partly(.unvalidated) : .works }
            return .unavailable(.scriptUnsupported)
        case .speakerLabels:
            // Language-agnostic, so it should run everywhere, but no Indian-language evidence exists yet.
            return .partly(.unvalidated)
        case .translateToEnglish:
            if id == "en" { return .unavailable(.noTranslationModel) }
            if translationChecked.contains(id) { return .partly(.lightlyChecked) }
            if hasTranslationModel.contains(id) { return .partly(.unvalidated) }
            if dialectsViaHindi.contains(id) { return .partly(.dialectViaHindi) }
            return .unavailable(.noTranslationModel)
        case .highlights:
            // Picks the speaker's own sentences, so it cannot invent facts, but weak transcripts give weak highlights.
            if let t = accuracyTier[id], t == "D" || t == "E" { return .partly(.lowAccuracy) }
            return .works
        case .textLanguage:
            // Notices mixed writing systems reliably. It cannot tell Hindi-belt languages apart, or say a language from Latin text.
            return .works
        }
    }

    /// The whole picture for one language, in feature order.
    static func profile(language id: String) -> [(feature: Feature, support: Support)] {
        Feature.allCases.map { ($0, support($0, language: id)) }
    }
}
