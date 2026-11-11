import Foundation

/// Translates saved transcripts into English with the on-phone model, one line at a time, and keeps the model loaded only
/// while it is in use. All the work runs off the main thread.
actor TranslationService {
    static let shared = TranslationService()

    enum Problem: Error, LocalizedError {
        case packMissing, outPackMissing, languageUnsupported(String), failed(String)
        var errorDescription: String? {
            switch self {
            case .packMissing: "The English translation pack is not on this \(Platform.device). Get it in Settings, Experimental."
            case .outPackMissing: "The translation-into-your-language pack is not on this \(Platform.device). Get it in Settings, Experimental."
            case .languageUnsupported(let l): "Translation to English is not available for \(l)."
            case .failed(let m): m
            }
        }
    }

    struct Output {
        let english: String
        /// True when the language was treated as Hindi (a Hindi-belt dialect), so the result is approximate.
        let approximate: Bool
    }

    private var translator: IndicTranslator?
    private var outTranslator: IndicTranslator?

    struct TargetOutput {
        let text: String
        /// The English in between, when the source was not English.
        let english: String?
        /// True when the source was a Hindi-belt dialect treated as Hindi.
        let approximate: Bool
    }

    /// Translates into one of the 22 languages (or English). Anything not in English goes to English first, then out of English,
    /// so a pair of Indian languages takes two steps and can lose some accuracy on the way. `englishIn` skips the first step
    /// when the English is already known.
    func translate(_ text: String, from source: String, to target: String, englishIn: String? = nil,
                   progress: @Sendable (Double) -> Void = { _ in }) throws -> TargetOutput {
        guard IndicText.flores[target] != nil else { throw Problem.languageUnsupported(Languages.byId(target).name) }
        guard FeaturePack.translationOut.isInstalled else { throw Problem.outPackMissing }
        var english = englishIn
        var approximate = false
        if english == nil {
            if source == "en" { english = text }
            else {
                let first = try translate(text, language: source) { progress($0 * 0.5) }
                english = first.english
                approximate = first.approximate
                translator = nil                      // free the memory before the second model loads
            }
        }
        guard let english else { throw Problem.failed("No English text to translate from.") }
        if outTranslator == nil {
            do { outTranslator = try IndicTranslator(directory: FeaturePack.translationOut.directory, threads: 3) }
            catch { throw Problem.failed("The translation model could not be loaded: \(error.localizedDescription)") }
        }
        guard let outTranslator else { throw Problem.outPackMissing }
        let lines = toLines(english)
        var out: [String] = []
        for (i, line) in lines.enumerated() {
            let pieces = Self.sentences(line).map { sentence in
                (try? outTranslator.translateFromEnglish(sentence, to: target).text) ?? sentence
            }
            out.append(pieces.joined(separator: " "))
            progress(0.5 + 0.5 * Double(i + 1) / Double(max(1, lines.count)))
        }
        self.outTranslator = nil
        return TargetOutput(text: out.joined(separator: "\n"), english: source == "en" ? nil : english, approximate: approximate)
    }

    /// Which model language a language id is translated as, or nil when it cannot be.
    static func modelLanguage(for language: String) -> (id: String, approximate: Bool)? {
        if IndicText.flores[language] != nil, Capabilities.hasTranslationModel.contains(language) { return (language, false) }
        if Capabilities.dialectsViaHindi.contains(language) { return ("hi", true) }
        return nil
    }

    func translate(_ text: String, language: String, progress: @Sendable (Double) -> Void = { _ in }) throws -> Output {
        guard let target = Self.modelLanguage(for: language) else {
            throw Problem.languageUnsupported(Languages.byId(language).name)
        }
        guard FeaturePack.translation.isInstalled else { throw Problem.packMissing }
        if translator == nil {
            do { translator = try IndicTranslator(directory: FeaturePack.translation.directory, threads: 3) }
            catch { throw Problem.failed("The translation model could not be loaded: \(error.localizedDescription)") }
        }
        guard let translator else { throw Problem.packMissing }
        let lines = toLines(text)
        var out: [String] = []
        for (i, line) in lines.enumerated() {
            // A line with no real share of Indian-language letters is already English and is kept as it is. A mixed line (Hindi
            // with English words) goes to the model whole, which passes the English words through.
            if Self.indicShare(line) < 0.1 { out.append(line) }
            else {
                let pieces = Self.sentences(line).map { sentence -> String in
                    (try? translator.translate(sentence, language: target.id).english) ?? sentence
                }
                out.append(pieces.joined(separator: " "))
            }
            progress(Double(i + 1) / Double(max(1, lines.count)))
        }
        return Output(english: out.joined(separator: "\n"), approximate: target.approximate)
    }

    func unload() { translator = nil; outTranslator = nil }

    /// The share of a line's letters that are not Latin.
    static func indicShare(_ line: String) -> Double {
        let h = Script.histogram(line)
        let total = h.reduce(0) { $0 + $1.count }
        guard total > 0 else { return 0 }
        return Double(h.filter { $0.script != .latin }.reduce(0) { $0 + $1.count }) / Double(total)
    }

    /// Splits a long line at sentence ends so each piece fits the model comfortably.
    static func sentences(_ line: String) -> [String] {
        var out: [String] = [], current = ""
        for ch in line {
            current.append(ch)
            if "।॥.?!؟۔".contains(ch), current.count > 12 { out.append(current.trimmingCharacters(in: .whitespaces)); current = "" }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { out.append(rest) }
        return out
    }
}
