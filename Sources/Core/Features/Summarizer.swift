import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Summaries of a transcript. Three ways, tried in this order, and the result always says which was used:
///  1. the Mac's own language model (Apple Intelligence), when the phone has it and it supports the text's language;
///  2. the same model on the English translation, when a translation exists;
///  3. highlights: the most representative sentences the speaker actually said (works everywhere and cannot invent anything).
enum Summarizer {
    enum Method: String, Codable { case appleModel, appleModelOnEnglish, highlights }

    struct Output {
        let text: String
        let method: Method
        /// Plain wording for a screen when the best method could not be used.
        let note: String?
    }

    /// Whether the phone's language model can be used right now, and why not when it cannot.
    static var appleModelStatus: (available: Bool, reason: String?) {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return (true, nil)
            case .unavailable(let why):
                switch why {
                case .deviceNotEligible: return (false, "This Mac does not support Apple Intelligence.")
                case .appleIntelligenceNotEnabled: return (false, "Apple Intelligence is switched off in \(Platform.settingsPhrase).")
                case .modelNotReady: return (false, "Apple's language model is still getting ready on this \(Platform.device).")
                @unknown default: return (false, "Apple's language model is not available.")
                }
            }
        }
        #endif
        return (false, "Needs Apple Intelligence.")
    }

    static func appleModelSupports(languageCode: String) -> Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) { return SystemLanguageModel.default.supportsLocale(Locale(identifier: languageCode)) }
        #endif
        return false
    }

    /// `language` is the app language id; `english` is an English translation if the caller has one.
    static func summarize(_ text: String, language: String, english: String?) async -> Output {
        let status = appleModelStatus
        if status.available {
            let code = language
            if appleModelSupports(languageCode: code), let s = await run(text, replyIn: "the same language as the transcript") {
                return Output(text: s, method: .appleModel, note: nil)
            }
            if let en = english, let s = await run(en, replyIn: "English") {
                return Output(text: s, method: .appleModelOnEnglish, note: "This summary is in English, written from the English translation.")
            }
        }
        let picks = Highlights.pick(from: text)
        let note = status.available ? "Apple's model does not support this language, so these are the key sentences." : status.reason
        return Output(text: picks.isEmpty ? text : picks.joined(separator: "\n"), method: .highlights, note: note)
    }

    private static func run(_ text: String, replyIn: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let session = LanguageModelSession(instructions: "You summarise transcripts of spoken conversation. Reply in \(replyIn), in three short sentences at most. Use only what the transcript says; never add facts.")
            do {
                let r = try await session.respond(to: "Summarise this transcript:\n\n\(text.prefix(6000))")
                let s = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            } catch { return nil }
        }
        #endif
        return nil
    }
}
