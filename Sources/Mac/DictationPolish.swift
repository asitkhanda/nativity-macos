import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The second pass, by the Mac's own language model (Apple Intelligence, or the English writing model where there is none; nothing is sent anywhere): it takes out ums,
/// false starts and repeats and applies spoken corrections ("Tuesday, no, Wednesday"), the way Granola and Wispr Flow tidy what
/// you said. It is told to change nothing else, gives up after a few seconds, and its answer is thrown away unless it uses
/// only words that were said, so it can never put words in your mouth.
enum DictationPolish {
    static func available(for language: String) -> Bool { language == "en" && (appleAvailable(for: language) || EnglishWriter.canWrite(language)) }

    /// The person's choice (Settings › Voice typing › Clean-up). Set whenever settings load or change.
    nonisolated(unsafe) static var preferred: CleanupEngine = .automatic

    /// True when the English dictation model, not Apple's, does the clean-up: it is downloaded and either chosen or left on Automatic.
    static func usesWriter(for language: String) -> Bool { !appleAvailable(for: language) && EnglishWriter.canWrite(language) }

    private static func appleAvailable(for language: String) -> Bool {
        if (EnglishWriter.forced || preferred != .apple) && EnglishWriter.canWrite(language) { return false }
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

    /// `timeout` is how long to wait for Apple's model before typing the text as it was said (the writing model gets twice as long).
    static func polish(_ text: String, language: String, context: Context? = nil, timeout: Double = 5) async -> String {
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
                group.addTask { try? await Task.sleep(for: .seconds(timeout * 2)); return nil }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first ?? text
            }
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let session = await MainActor.run { ApplePolishWarmup.takeSession(instructions: context?.instructions) }
            defer { Task { @MainActor in ApplePolishWarmup.ensurePrewarmed() } }
            #if DEBUG
            let t0 = Date()
            defer { print("NVAPPLE \(text.split(separator: " ").count) words in \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
            #endif
            return await withTaskGroup(of: String?.self) { group in
                group.addTask {
                    guard let r = try? await session.respond(to: text) else { return nil }
                    let out = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    #if DEBUG
                    if text.lowercased().contains("no wait") { print("NVIO in: \(text)\nNVIO out: \(out)") }
                    #endif
                    return Self.faithful(out, to: text, context: context) ? out : nil
                }
                group.addTask { try? await Task.sleep(for: .seconds(timeout)); return nil }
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
