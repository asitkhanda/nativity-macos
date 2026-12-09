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
            // The speech models sometimes run "um" into the next word and write it in capitals ("UMI think" for "um I think").
            text = text.replacingOccurrences(of: "\\b(?:UM|UH)(?=I\\b)", with: "", options: .regularExpression)
            for filler in ["um+", "uh+", "uhm+", "erm+", "er", "ah+", "hmm+", "mm+"] {
                // Not next to a hyphen: "uh-huh" is a reply, not a filler.
                text = text.replacingOccurrences(of: "(?i),?\\s*(?<![-\\w])\(filler)(?![-\\w])[,.]?", with: "", options: .regularExpression)
            }
            // "I I think", "to to": a short word said twice in a row.
            text = text.replacingOccurrences(of: "(?i)\\b(\\w{1,2})(\\s+\\1\\b)+", with: "$1", options: .regularExpression)
            // Deterministic restart & hesitation cleanup when the user self-corrects ("clear no is it gonna clear it up", "as a I don't know as a").
            text = collapseEnglishRestarts(text)
            text = text.replacingOccurrences(of: "(?i)\\s*\\bnew paragraph\\b[.,]?\\s*", with: "\n\n", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?i)\\s*\\bnew line\\b[.,]?\\s*", with: "\n", options: .regularExpression)
            // Fix spacing before/after punctuation and standalone lowercase "i" / common contractions.
            text = text.replacingOccurrences(of: "\\s+([,.;!?])", with: "$1", options: .regularExpression)
            text = text.replacingOccurrences(of: "([,;!?])([A-Za-z])", with: "$1 $2", options: .regularExpression)
            // A period needs a space after it only where a sentence ends and the next one starts with a capital ("end.Next"). Not inside
            // "p.m.", "e.g.", "example.com" or "file.txt", where it is part of the word.
            text = text.replacingOccurrences(of: "(?<=\\p{L}{2})\\.(?=\\p{Lu}\\p{Ll})", with: ". ", options: .regularExpression)
            text = text.replacingOccurrences(of: "(?<![\\p{L}.])i(?![\\p{L}]|\\.\\p{L})", with: "I", options: .regularExpression)
            for (wrong, right) in [
                ("i'm", "I'm"), ("i've", "I've"), ("i'll", "I'll"), ("i'd", "I'd"),
                ("dont", "don't"), ("cant", "can't"), ("wont", "won't"), ("didnt", "didn't"),
                ("doesnt", "doesn't"), ("isnt", "isn't"), ("arent", "aren't"), ("wasnt", "wasn't"), ("werent", "weren't"),
            ] {
                text = text.replacingOccurrences(of: "(?i)\\b\(wrong)\\b", with: right, options: .regularExpression)
            }
            text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
            // Capitalize sentence starts after '.', '?', '!', or newline.
            text = capitalizeSentences(text)
        }

        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Capital letter at the start, only in scripts that have capitals.
        if let first = text.unicodeScalars.first, first.properties.changesWhenUppercased, first.value < 0x250 {
            text = text.prefix(1).uppercased() + text.dropFirst()
        }
        return text
    }

    /// Short forms whose period does not end a sentence ("Dr. Rao", "Mr. Shah"). "p.m.", "e.g." and "U.S." are found by their shape.
    private static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "vs", "jr", "sr", "st", "prof"]

    /// True when the period at `index` is part of an abbreviation, so the next word does not start a sentence.
    private static func isAbbreviationPeriod(_ chars: [Character], _ index: Int) -> Bool {
        var start = index
        while start > 0, chars[start - 1].isLetter || chars[start - 1] == "." { start -= 1 }
        let token = String(chars[start..<index]).lowercased()
        if abbreviations.contains(token) { return true }
        // Single letters joined by periods: "p.m", "e.g", "i.e", "u.s".
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { $0.count == 1 }
    }

    private static func capitalizeSentences(_ s: String) -> String {
        let chars = Array(s)
        var out = ""
        var capNext = true
        for (i, ch) in chars.enumerated() {
            if capNext && ch.isLetter {
                out.append(contentsOf: String(ch).uppercased())
                capNext = false
            } else {
                out.append(ch)
                if ch == "." {
                    // A sentence ends at a period followed by a space or the end, unless the period belongs to an abbreviation.
                    // "example.com" and "3.5" keep what follows as it is.
                    let atEnd = i + 1 >= chars.count || chars[i + 1].isWhitespace
                    capNext = atEnd && !isAbbreviationPeriod(chars, i)
                } else if ch == "?" || ch == "!" || ch == "\n" {
                    capNext = true
                } else if !ch.isWhitespace {
                    capNext = false
                }
            }
        }
        return out
    }

    private static func collapseEnglishRestarts(_ s: String) -> String {
        var out = s
        // 1. Mid-clause hesitation flanked by a repeated 1-3 word phrase: "as a I don't know as a" -> "as a"
        out = out.replacingOccurrences(
            of: "(?i)\\b([A-Za-z']+(?:\\s+[A-Za-z']+){0,2}),?\\s+(?:I don't know|I dont know|you know|I mean|wait|sorry),?\\s+\\1\\b",
            with: "$1",
            options: .regularExpression
        )
        // 2. Spoken restart with "no" / "no wait" / "wait no" / "I mean" where the 2-3 word prefix restarts:
        //    e.g. "is it gonna clear no is it gonna clear it up" -> "is it gonna clear it up"
        out = out.replacingOccurrences(
            of: "(?i)\\b([A-Za-z']+\\s+[A-Za-z']+)(?:\\s+[A-Za-z']+){1,4},?\\s+(?:no(?:\\s+wait)?|wait\\s+no|I\\s+mean|actually|sorry),?\\s+\\1\\b",
            with: "$1",
            options: .regularExpression
        )
        // 3. Adjacent repeated 2-4 word phrases: "we should meet we should meet" -> "we should meet"
        out = out.replacingOccurrences(
            of: "(?i)\\b([A-Za-z']+(?:\\s+[A-Za-z']+){1,3})\\s+\\1\\b",
            with: "$1",
            options: .regularExpression
        )
        return out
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
                ? "Removing ums needs Apple Intelligence (macOS 26) or the English dictation model, which Nativity downloads by itself when your Mac is on Wi-Fi (Voice typing › Clean-up)."
                : "Removing ums needs Apple Intelligence, which arrived in macOS 26, so only simple tidying is applied."
        }
        let status = AppleModel.status
        if !status.available { return status.reason }
        if !AppleModel.supports(languageCode: language) { return "Apple Intelligence does not read \(Languages.byId(language).name) yet, so only simple tidying is applied." }
        return nil
    }

    /// Polishing runs when text has fillers, stutters, spoken corrections, or broken/unpunctuated multi-clause speech.
    static func needsPolish(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard words.count > 2 else { return false }
        let fillers: Set<String> = ["um", "uh", "umm", "uhh", "erm", "er", "hmm", "mm"]
        if words.contains(where: fillers.contains) { return true }
        // The same word twice in a row ("the the") is a stutter or restart.
        for i in 1..<words.count where words[i] == words[i - 1] && words[i].count > 1 { return true }
        let joined = " " + words.joined(separator: " ") + " "
        let cues = [" i mean ", " no wait ", " wait no ", " sorry ", " scratch that ", " or rather ", " i meant ", " actually no ", " you know ", " kind of ", " sort of ", " no no ", " i don't know ", " i dont know ", " no ", " wait ", " actually ", " forgot ", " forget ", " never mind ", " maybe ", " like ", " yeah "]
        if cues.contains(where: { joined.contains($0) }) { return true }
        // Repeated 2-word phrase within a window ("if I try ... if I try", "is it gonna ... is it gonna", "as a ... as a") signals a restart.
        if words.count >= 5 {
            for i in 0..<(words.count - 2) {
                let bigram = (words[i], words[i + 1])
                let limit = min(words.count - 1, i + 18)
                for j in (i + 2)..<limit where words[j] == bigram.0 && words[j + 1] == bigram.1 {
                    return true
                }
            }
        }
        // Unpunctuated / broken multi-clause English sentences (5+ words missing ending punctuation or 12+ words without internal breaks).
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasEndPunct = trimmed.last.map { ".?!".contains($0) } ?? false
        if words.count >= 5 && !hasEndPunct { return true }
        if words.count >= 12 && !trimmed.contains(",") && !trimmed.contains(".") && !trimmed.contains("?") { return true }
        return false
    }

    /// Prewarms the on-device language model ahead of finishing dictation so polish completes in ~0.6s instead of cold-starting.
    @MainActor
    static func prepare(for language: String) {
        guard language == "en" else { return }
        if !appleAvailable(for: language) {
            if EnglishWriter.canWrite(language) { Task { await EnglishWriter.shared.warm() } }
            return
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { ApplePolishWarmup.ensurePrewarmed() }
        #endif
    }

    /// What Smart clean-up tells the model: where the words are going and the words the speaker is likely to use.
    struct Context: Sendable {
        var app: String?
        var terms: [String]
        var vocabulary: Set<String> { Set(terms.flatMap { $0.lowercased().split(separator: " ").map(String.init) }) }
        var instructions: String {
            var out = EnglishWriter.dictationInstructions
            out += "\n\nThe speaker is typing into \(app ?? "an app")."
            if !terms.isEmpty { out += " Words they use, spelt exactly: " + terms.joined(separator: ", ") + ". If a heard word sounds like one of these, use it." }
            return out
        }
        static let tech = ["iOS", "macOS", "iPhone", "iPad", "Mac", "Xcode", "Swift", "SwiftUI", "GitHub", "API", "App Store", "Homebrew", "Nativity", "Claude", "Anthropic"]
    }

    static func polish(_ text: String, language: String, context: Context? = nil) async -> String {
        // A very long dictation is left as it was said: polishing it would take long and the model drifts over long text.
        // English only. Its cues are English fillers, and the Indian languages say words twice on purpose ("धीरे धीरे", "बार बार"),
        // which a stutter rule would wrongly take out.
        guard language == "en", text.count > 12, text.split(separator: " ").count <= 400, context != nil ? text.split(separator: " ").count >= 5 : needsPolish(text), available(for: language) else { return text }
        if !appleAvailable(for: language) {
            // No Apple Intelligence: the English dictation model does the same job, and gets longer because it may have to load first.
            return await withTaskGroup(of: String?.self) { group in
                group.addTask {
                    let budget = 120 + text.split(separator: " ").count * 3
                    guard let out = await EnglishWriter.shared.clean(text, app: context?.app, terms: context?.terms ?? [], maxTokens: budget) else { return nil }
                    return Self.faithful(out, to: text, context: context) ? out : nil
                }
                group.addTask { try? await Task.sleep(for: .seconds(10)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first ?? text
            }
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let session = await MainActor.run { ApplePolishWarmup.takeSession(instructions: context?.instructions) }
            defer { Task { @MainActor in ApplePolishWarmup.ensurePrewarmed() } }
            return await withTaskGroup(of: String?.self) { group in
                group.addTask {
                    guard let r = try? await session.respond(to: text) else { return nil }
                    let out = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    return Self.faithful(out, to: text, context: context) ? out : nil
                }
                group.addTask { try? await Task.sleep(for: .seconds(5)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first ?? text
            }
        }
        #endif
        return text
    }

    /// True when `out` is the said text with only fillers, stutters, restarts and taken-back corrections removed. See `PolishCheck`.
    static func faithful(_ out: String, to original: String, context: Context? = nil) -> Bool {
        PolishCheck.faithful(out, to: original, relaxed: context != nil, vocabulary: context?.vocabulary ?? [])
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
@MainActor
private enum ApplePolishWarmup {
    private static var standby: LanguageModelSession?

    static func ensurePrewarmed() {
        guard standby == nil else { return }
        let s = LanguageModelSession(instructions: EnglishWriter.dictationInstructions)
        s.prewarm()
        standby = s
    }

    static func takeSession(instructions: String? = nil) -> LanguageModelSession {
        if let instructions { return LanguageModelSession(instructions: instructions) }
        if let ready = standby {
            standby = nil
            return ready
        }
        let s = LanguageModelSession(instructions: EnglishWriter.dictationInstructions)
        s.prewarm()
        return s
    }
}
#endif
