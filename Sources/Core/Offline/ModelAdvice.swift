import Foundation

/// Which offline model reads each language best, from our own measurements, so the app can say so in plain words.
///
/// The numbers are word error rates (lower is better) on 30 read-aloud FLEURS test clips per language, run through the models
/// exactly as the app runs them (7 November 2026). They measure careful, read speech. Lite's strength, English words kept in
/// English letters in mixed speech, is not in these numbers; on a Hindi and English test it was far ahead of the other two.
/// Languages missing here were not measured and get no comparison.
enum ModelAdvice {
    struct Row { let lite: Double; let quick: Double?; let accurate: Double; var vaani: Double? = nil }

    // SraVaani's numbers are our own run of the same kind (30 FLEURS test clips a language, first in the archive's order), made
    // with its int8 encoder in a Python test rather than in the app, so they are indicative, not exact.
    static let readSpeech: [String: Row] = [
        "hi": Row(lite: 19.3, quick: 10.0, accurate: 12.4, vaani: 10.5),
        "bn": Row(lite: 28.2, quick: 16.3, accurate: 14.8, vaani: 16.0),
        "ta": Row(lite: 37.8, quick: 31.7, accurate: 30.5, vaani: 28.8),
        "te": Row(lite: 33.9, quick: 22.8, accurate: 19.4, vaani: 20.4),
        "or": Row(lite: 38.5, quick: 29.0, accurate: 30.2, vaani: 23.8),
        "mr": Row(lite: 29.4, quick: 20.1, accurate: 18.4, vaani: 16.9),
        "gu": Row(lite: 31.1, quick: 24.1, accurate: 19.4, vaani: 20.7),
        "kn": Row(lite: 33.0, quick: 19.0, accurate: 18.8, vaani: 22.1),
        "ml": Row(lite: 32.8, quick: 32.2, accurate: 23.1, vaani: 19.2),
        "pa": Row(lite: 36.8, quick: 25.6, accurate: 23.4, vaani: 18.7),
        "ur": Row(lite: 38.7, quick: 31.6, accurate: 28.9),
        "as": Row(lite: 37.4, quick: nil, accurate: 21.2, vaani: 23.0),
        "ne": Row(lite: 44.4, quick: 32.8, accurate: 28.2, vaani: 30.1),
    ]

    /// SraVaani's average error rate on its own model card, for every language it reads (lower is better).
    static let vaaniCard: [String: Double] = [
        "as": 19.4, "bn": 19.8, "brx": 20.9, "doi": 32.0, "gu": 19.0, "hi": 12.4, "kn": 27.4, "kok": 54.7, "mai": 27.5, "ml": 27.7,
        "mni": 41.6, "mr": 19.7, "ne": 31.3, "or": 25.7, "pa": 20.2, "sa": 36.4, "sat": 57.3, "sd": 23.2, "ta": 26.2, "te": 25.1,
        "angami": 78.3, "angika": 31.4, "ao": 57.7, "awadhi": 43.8, "bajjika": 34.4, "bearybashe": 77.8, "bhili": 73.5, "bhojpuri": 27.8,
        "bundeli": 36.0, "chakhesang": 75.8, "chakma": 51.2, "chhattisgarhi": 27.4, "en": 14.8, "garhwali": 53.5, "garo": 9.5, "gondi": 82.8,
        "halbi": 51.6, "haryanvi": 48.1, "idu": 64.1, "jaipuri": 28.1, "karbi": 63.3, "khariboli": 27.0, "khortha": 41.3, "kokborok": 68.2,
        "kumaoni": 30.4, "kurukh": 75.8, "magadhi": 30.4, "malvani": 30.4, "marwari": 39.7, "mizo": 25.3, "nagamese": 50.1, "nagpuri": 58.8,
        "nyishi": 91.9, "rajasthani": 41.8, "rengma": 71.7, "rongmei": 92.4, "sadri": 58.8, "sambalpuri": 62.7, "sumi": 78.5, "surgujia": 37.5,
        "surjapuri": 69.1, "tagin": 61.1, "thethi": 41.2, "tulu": 57.3, "wancho": 67.6,
    ]

    /// True for a language that only SraVaani reads and where it is weak, so the person is told what to expect.
    static func isExperimental(_ language: String) -> Bool {
        guard let wer = vaaniCard[language], OfflineCatalog.shared.hasVaani(language) else { return false }
        let onlyVaani = !OfflineCatalog.shared.hasAccurate(language)
        return onlyVaani && wer > 40
    }

    private static func error(_ row: Row, _ tier: OfflineTier) -> Double? {
        switch tier {
        case .lite: row.lite
        case .quick: row.quick
        case .accurate: row.accurate
        case .vaani: row.vaani
        case .english: nil
        }
    }

    /// Roughly how big each model is, to prefer the lighter one when two read a language equally well.
    private static let lightToHeavy: [OfflineTier] = [.lite, .quick, .vaani, .accurate]

    /// The model that read this language most precisely. Where two are within 2 points, the lighter one wins. Nil when the
    /// language was not measured, except that a language only SraVaani reads is its.
    static func mostPrecise(_ language: String) -> OfflineTier? {
        guard let row = readSpeech[language] else {
            let c = OfflineCatalog.shared
            return (!c.hasAccurate(language) && c.hasVaani(language)) ? .vaani : nil
        }
        let scored = lightToHeavy.compactMap { t in error(row, t).map { (t, $0) } }
        guard let best = scored.map(\.1).min() else { return nil }
        return scored.first { $0.1 <= best + 2 }?.0
    }

    /// The model to download first: the one that read the language best, unless that is the big Accurate model (about 680 MB),
    /// which is too much for a first run, where the tiny Shruti model gets people started at once. A language nothing but
    /// SraVaani reads gets SraVaani.
    static func firstTier(_ language: String) -> OfflineTier {
        #if os(macOS)
        // The Mac starts everyone on IndicConformer, or on the only model that reads the language. A more precise model is offered
        // when the language is chosen (`suggestion`), never downloaded unasked.
        return OfflineCatalog.shared.effectiveTier(.quick, language: language)
        #else
        switch mostPrecise(language) {
        case .quick?: .quick
        case .vaani?: .vaani
        default: .lite
        }
        #endif
    }

    /// A model that read this language clearly better than the one in use (4 points of word error or more in our tests), so the
    /// person can be offered it when they switch to the language. Nil when there is nothing worth offering.
    struct Suggestion { let tier: OfflineTier; let mineError: Double; let bestError: Double }
    static func suggestion(for language: String, using tier: OfflineTier) -> Suggestion? {
        guard tier != .lite, let best = mostPrecise(language), best != tier, let row = readSpeech[language],
              let mine = error(row, tier), let top = error(row, best), mine - top >= 4,
              OfflineCatalog.shared.package(best, language: language) != nil else { return nil }
        return Suggestion(tier: best, mineError: mine, bestError: top)
    }

    /// A plain word for how this model compares with the others on offer for the language, worked out rather than written down:
    /// the smallest and quickest is "Fastest", the one that read best in our tests is "Most accurate", and one in between is
    /// "Balanced" (or "Largest" when it is bigger than the most accurate one and no more precise). A new model gets a badge by the same rules, and the others re-rank around it. Nil when a model is the only
    /// choice, or when there is nothing worth saying.
    static func badge(for tier: OfflineTier, language: String) -> String? {
        let catalog = OfflineCatalog.shared
        let options: [(tier: OfflineTier, bytes: Int64)] = OfflineTier.allCases.compactMap { t in
            // A tier that falls back to another for this language is the same model, so it is not a separate option.
            guard catalog.effectiveTier(t, language: language) == t, let p = catalog.package(t, language: language) else { return nil }
            return (t, p.totalBytes)
        }
        guard options.count > 1, options.contains(where: { $0.tier == tier }) else { return nil }
        let fastest = options.min { $0.bytes < $1.bytes }!.tier
        let mostAccurate = mostPrecise(language).flatMap { best in options.contains { $0.tier == best } ? best : nil }
        if tier == fastest { return "Fastest" }
        if tier == mostAccurate { return "Most accurate" }
        // Neither the quickest nor the best reader. Between the two in size it is a fair middle; bigger than the best reader
        // it only costs more space, and the badge says so rather than calling it balanced.
        let mine = options.first { $0.tier == tier }!.bytes
        if let best = mostAccurate, let bestBytes = options.first(where: { $0.tier == best })?.bytes, mine > bestBytes { return "Largest" }
        return "Balanced"
    }

    /// A short, plain sentence for the model that is selected, or nil when there is nothing useful to say.
    static func hint(for tier: OfflineTier, language: Lang) -> String? {
        if isExperimental(language.id) {
            return "\(OfflineTier.vaani.title) is the only model that reads \(language.name), and it is still early for this language, so expect mistakes."
        }
        guard let row = readSpeech[language.id], let best = mostPrecise(language.id) else {
            return tier == .lite ? "\(OfflineTier.lite.title) is the fastest and lightest. We have not compared the models for \(language.name) yet." : nil
        }
        let mine = error(row, tier) ?? .infinity
        let top = error(row, best) ?? mine
        if tier == .lite {
            let gap = mine - top
            guard gap >= 4 else { return "\(OfflineTier.lite.title) is the fastest, and works well for \(language.name)." }
            return "\(OfflineTier.lite.title) is the fastest and keeps English words in English letters. For careful dictation in \(language.name), \(best.title) read more precisely in our tests."
        }
        if best != tier, mine - top >= 4 { return "\(best.title) read \(language.name) more precisely in our tests." }
        if best != tier, let a = lightToHeavy.firstIndex(of: best), let b = lightToHeavy.firstIndex(of: tier), a < b {
            return "\(best.title) read \(language.name) just as precisely in our tests, with a smaller download."
        }
        return nil
    }

    /// Shown when the language changes and the model now in use is not the one that read the new language best.
    static func switchHint(to language: Lang, using tier: OfflineTier) -> String? {
        guard tier != .lite, let best = mostPrecise(language.id), best != tier, let row = readSpeech[language.id],
              let mine = error(row, tier), let top = error(row, best), mine - top >= 4 else { return nil }
        return "For \(language.name), \(best.title) read more precisely in our tests."
    }
}
