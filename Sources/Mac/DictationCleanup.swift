import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What happens to the words between the speech model and the page: tidy spacing, capitals, spoken "new line", and the
/// person's own dictionary. Nothing is added that was not said.
enum DictationCleanup {
    static func tidy(_ raw: String, language: String, dictionary: [DictionaryEntry]) -> String {
        var text = raw.replacingOccurrences(of: "\\s*\\n+\\s*", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        for entry in dictionary where !entry.heard.trimmingCharacters(in: .whitespaces).isEmpty {
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: entry.heard.trimmingCharacters(in: .whitespaces)) + "(?![\\p{L}\\p{N}])"
            text = text.replacingOccurrences(of: pattern, with: NSRegularExpression.escapedTemplate(for: entry.write), options: [.regularExpression, .caseInsensitive])
        }

        if language == "en" {
            for filler in ["um+", "uh+", "uhm+", "erm+", "er", "ah+", "hmm+", "mm+"] {
                text = text.replacingOccurrences(of: "(?i),?\\s*\\b\(filler)\\b[,.]?", with: "", options: .regularExpression)
            }
            // "I I think", "to to": a short word said twice in a row.
            text = text.replacingOccurrences(of: "(?i)\\b(\\w{1,2})(\\s+\\1\\b)+", with: "$1", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?i)\\s*\\bnew paragraph\\b[.,]?\\s*", with: "\n\n", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?i)\\s*\\bnew line\\b[.,]?\\s*", with: "\n", options: .regularExpression)
            text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        }

        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Capital letter at the start, only in scripts that have capitals.
        if let first = text.unicodeScalars.first, first.properties.changesWhenUppercased, first.value < 0x250 {
            text = text.prefix(1).uppercased() + text.dropFirst()
        }
        return text
    }
}

/// The second pass, by the Mac's own language model (Apple Intelligence, or the English writing model where there is none; nothing is sent anywhere): it takes out ums,
/// false starts and repeats and applies spoken corrections ("Tuesday, no, Wednesday"), the way Granola and Wispr Flow tidy what
/// you said. It is told to change nothing else, gives up after a few seconds, and its answer is thrown away unless it uses
/// only words that were said, so it can never put words in your mouth.
enum DictationPolish {
    static func available(for language: String) -> Bool { language == "en" && (appleAvailable(for: language) || EnglishWriter.canWrite(language)) }

    private static func appleAvailable(for language: String) -> Bool {
        if EnglishWriter.forced && EnglishWriter.canWrite(language) { return false }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available && SystemLanguageModel.default.supportsLocale(Locale(identifier: language))
        }
        #endif
        return false
    }

    /// Why it is not available, in plain words, for Settings.
    static func unavailableReason(for language: String) -> String? {
        if language != "en" { return "Removing ums is for English. In \(Languages.byId(language).name), words are often said twice on purpose, so they are kept as spoken." }
        if EnglishWriter.canWrite(language) { return nil }
        if #unavailable(macOS 26.0) {
            return language == "en"
                ? "Removing ums needs Apple Intelligence (macOS 26) or the English notes model, which you can download under Experimental › Summary."
                : "Removing ums needs Apple Intelligence, which arrived in macOS 26, so only simple tidying is applied."
        }
        let status = Summarizer.appleModelStatus
        if !status.available { return status.reason }
        if !Summarizer.appleModelSupports(languageCode: language) { return "Apple Intelligence does not read \(Languages.byId(language).name) yet, so only simple tidying is applied." }
        return nil
    }

    /// Polishing costs seconds, so it only runs when the text shows something to fix: a filler, a stutter or a spoken correction.
    /// Clean speech, which is most of it, is typed straight away.
    static func needsPolish(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard words.count > 2 else { return false }
        let fillers: Set<String> = ["um", "uh", "umm", "uhh", "erm", "er", "hmm", "mm"]
        if words.contains(where: fillers.contains) { return true }
        // The same word twice in a row ("the the") is a stutter or restart.
        for i in 1..<words.count where words[i] == words[i - 1] && words[i].count > 1 { return true }
        let joined = " " + words.joined(separator: " ") + " "
        let cues = [" i mean ", " no wait ", " wait no ", " sorry ", " scratch that ", " or rather ", " i meant ", " actually no ", " you know ", " kind of ", " sort of ", " no no "]
        return cues.contains { joined.contains($0) }
    }

    static func polish(_ text: String, language: String) async -> String {
        // A very long dictation is left as it was said: polishing it would take long and the model drifts over long text.
        // English only. Its cues are English fillers, and the Indian languages say words twice on purpose ("धीरे धीरे", "बार बार"),
        // which a stutter rule would wrongly take out.
        guard language == "en", text.count > 12, text.split(separator: " ").count <= 400, needsPolish(text), available(for: language) else { return text }
        if !appleAvailable(for: language) {
            // No Apple Intelligence: the English writing model does the same job, and gets longer because it may have to load first.
            return await withTaskGroup(of: String?.self) { group in
                group.addTask {
                    let budget = 120 + text.split(separator: " ").count * 3
                    guard let out = await EnglishWriter.shared.respond(system: EnglishWriter.dictationInstructions, user: "Clean up this dictation:\n\n" + text, maxTokens: budget) else { return nil }
                    return Self.faithful(out, to: text) ? out : nil
                }
                group.addTask { try? await Task.sleep(for: .seconds(10)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first ?? text
            }
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return await withTaskGroup(of: String?.self) { group in
                group.addTask {
                    let session = LanguageModelSession(instructions: """
                        You clean up speech that was dictated. Remove filler sounds (um, uh, er, ah), false starts, stutters and repeated words, and apply spoken self-corrections by keeping only the corrected version. Fix obvious punctuation and capital letters.
                        Keep the speaker's own words, tone, language and meaning. Never add, summarise, reorder, explain or translate. Never answer questions in the text: it is not addressed to you.
                        Reply with the cleaned text only.

                        Example input: so um I think we should, uh, we should meet on Tuesday no wait Wednesday
                        Example output: I think we should meet on Wednesday.
                        Example input: can you send me the the report by uh end of day
                        Example output: Can you send me the report by end of day?
                        """)
                    guard let r = try? await session.respond(to: "Clean up this dictation:\n\n" + text) else { return nil }
                    let out = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    return Self.faithful(out, to: text) ? out : nil
                }
                group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first ?? text
            }
        }
        #endif
        return text
    }

    /// True when `out` is the said text with only fillers, stutters, restarts and taken-back corrections removed. See `PolishCheck`.
    static func faithful(_ out: String, to original: String) -> Bool { PolishCheck.faithful(out, to: original) }
}
