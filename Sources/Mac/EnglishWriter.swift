import Foundation
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// The Mac's own English dictation clean-up model (a Qwen3.5-0.8B fine-tune, run on the GPU with MLX) for people whose Mac has no Apple
/// Intelligence. It tidies dictation completely offline. It is the same job Apple's model does, with the same safety net: the result is
/// checked against what was said (`PolishCheck`) and the text is typed as spoken if it does not hold.
///
/// The model arrives as the "writer" pack from the mirror. It is loaded the first time it is needed and let go after a few idle
/// minutes, because it holds about 1.3 GB while loaded.
///
/// It was fine-tuned on one exact prompt, so it is not given `dictationInstructions` (those are for Apple's model). `clean` builds the
/// prompt it was trained on: one user turn, no system message, thinking off.
actor EnglishWriter {
    static let shared = EnglishWriter()

    private var container: ModelContainer?
    private var unloadTask: Task<Void, Never>?
    private static let idleSeconds: Double = 600

    #if DEBUG
    /// `-forcewriter` makes the writing model do the work even where Apple Intelligence could, to test it.
    nonisolated static let forced = CommandLine.arguments.contains("-forcewriter")
    #else
    nonisolated static let forced = false
    #endif

    /// True when the pack is on this Mac and the language is one it writes well. English only: it was tested on nothing else.
    nonisolated static func canWrite(_ language: String) -> Bool { language == "en" && FeaturePack.writer.isInstalled }

    private func load() async throws -> ModelContainer {
        if let container { return container }
        let loaded = try await loadModelContainer(from: FeaturePack.writer.directory, using: #huggingFaceTokenizerLoader())
        container = loaded
        return loaded
    }

    /// Loads the model ahead of time, so the first dictation is not the one that waits for it.
    func warm() async { _ = try? await load(); scheduleUnload() }

    func unload() { container = nil; unloadTask?.cancel() }

    /// The clean-up model's own prompt (Muesli v15, byte for byte; it was trained on this and does worse with any other wording).
    static let cleanupPrompt = """
        Clean up speech-to-text transcription. Only make changes when there is a clear error. If the text is already correct, output it exactly as-is.

        The user input may include an <APP-CONTEXT> section with focused app, document, URL, selected text, or OCR screen text. Use it only to resolve obvious transcription errors, names, acronyms, and formatting intent. Never copy app context into the output unless the user dictated it.

        You may: fix obvious misspellings, remove filler words (um, uh, like), apply 'scratch that' deletions, and format numbered or bullet lists when dictated.

        Do not: paraphrase, reword, add words, remove meaningful words, change the meaning in any way, wrap the output in markdown, code fences, tags, labels, or commentary, or repeat the output more than once. Preserve the speaker's original phrasing.
        """

    /// The one user turn the model expects: its prompt, a blank line, the optional app context, then the raw transcript.
    static func cleanupUserTurn(_ text: String, app: String?, terms: [String]) -> String {
        // Names and words come from the person's settings and learned words (and may have been imported from a file), so they are kept to
        // one plain line each: nothing in them can close the context block or start a new instruction.
        func plain(_ s: String) -> String { String(s.filter { $0 != "<" && $0 != ">" && !$0.isNewline }.prefix(80)) }
        let app = app.map(plain), terms = terms.map(plain).filter { !$0.isEmpty }
        var block = ""
        if app != nil || !terms.isEmpty {
            block = "<APP-CONTEXT>\nApp: \(app ?? "unknown")\n"
            if !terms.isEmpty { block += "Document context: words the speaker uses, spelt exactly: " + terms.joined(separator: ", ") + "\n" }
            block += "</APP-CONTEXT>\n\n"
        }
        return cleanupPrompt + "\n\n" + block + text
    }

    /// Cleans one dictation with the model's own prompt. Greedy, no thinking. Returns nil if anything goes wrong, or if the answer is empty
    /// or more than three times as long as what was said (the model's authors advise typing the raw text in those cases).
    func clean(_ text: String, app: String?, terms: [String], maxTokens: Int) async -> String? {
        guard let out = await respond(system: nil, user: Self.cleanupUserTurn(text, app: app, terms: terms), maxTokens: maxTokens) else { return nil }
        return out.count <= max(40, text.count * 3) ? out : nil
    }

    /// One question, one answer: `system` says the job (nil sends the user turn alone) and `user` is the text. Greedy, no thinking, so the same text gives the same
    /// answer. Returns nil if anything goes wrong.
    func respond(system: String?, user: String, maxTokens: Int) async -> String? {
        unloadTask?.cancel()
        defer { scheduleUnload() }
        guard let container = try? await load() else { return nil }
        let session = ChatSession(container, instructions: system,
                                  generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0),
                                  additionalContext: ["enable_thinking": false])
        guard let text = try? await session.respond(to: user) else { return nil }
        var out = text.replacingOccurrences(of: "(?s)<think>.*?</think>", with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "(?m)^#{1,6}\\s*", with: "", options: .regularExpression)  // "# Summary" -> "Summary"
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? nil : out
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.idleSeconds))
            if !Task.isCancelled { await self?.unload() }
        }
    }

    // MARK: The two jobs

    #if DEBUG
    /// `NV_INSTR=short|minimal` swaps Apple's instructions for shorter ones, to measure what the length costs.
    static var dictationInstructions: String {
        switch ProcessInfo.processInfo.environment["NV_INSTR"] {
        case "short": return shortInstructions
        case "minimal": return minimalInstructions
        default: return fullInstructions
        }
    }
    static let shortInstructions = """
        Clean up raw voice dictation. Keep every sentence, in order. Remove fillers (um, uh, you know) and stutters. Remove only the fragment that was taken back (a false start said again, or the word before "no wait" / "I mean"). Fix punctuation and capitalization. Never delete a whole sentence, summarise, or add facts. Return ONLY the cleaned text.
        """
    static let minimalInstructions = "Clean up this dictation: remove fillers and anything the speaker took back (\"no wait\"), fix punctuation. Keep all else. Return only the text."
    #else
    static var dictationInstructions: String { fullInstructions }
    #endif

    static let fullInstructions = """
        You clean up raw voice dictation into the written text the speaker meant. Keep every sentence and idea they said, in order.
        Do:
        - Remove filler words (um, uh, er, ah, you know) and stutters.
        - Remove only the small fragment that was taken back: a false start that is said again, or the word before "no wait" / "I mean".
        - Fix punctuation and capitalization, and split run-on speech into sentences.
        - Correct a word that was clearly misheard or misspelt, only when the right word is obvious from context (\"io macOS\" to \"iOS macOS\", \"ma\" to \"Mac\"). Never swap in a different word.
        Never delete a whole sentence or a pause-separated thought, and never summarise or shorten. Do not add facts or answer questions.
        Return ONLY the cleaned text.

        Examples:
        Input: so um I think we should, uh, we should meet on Tuesday no wait Wednesday
        Output: I think we should meet on Wednesday.
        Input: If I try to speak now, is it gonna clear no is it gonna clear it up or is it gonna spit it out as a I don't know as a messed up text? I stopped for a bit and then I carried on talking
        Output: If I try to speak now, is it gonna clear it up or is it gonna spit it out as a messed up text? I stopped for a bit and then I carried on talking.
        """

    static let notesInstructions = """
        You write meeting notes. Use only what the transcript and the person's own notes say; never add facts, names or dates.
        Reply in the same language as the transcript, in plain text with these three headings, each on its own line: Summary, Key points, Action items.
        Summary is at most three sentences. Key points and Action items are short lines starting with "• ". If there are no action items, write "• None".
        The person's own notes show what mattered to them, so give those points priority. When something was decided and then changed, use the final decision. Action items name who does what and by when if said.
        """
}
