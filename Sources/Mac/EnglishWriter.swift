import Foundation
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// The Mac's own English writing model (Qwen3.5, run on the GPU with MLX) for people whose Mac has no Apple Intelligence. It tidies
/// dictation and writes meeting notes, completely offline. It is the same job Apple's model does, with the same instructions and the
/// same safety net: dictation is still checked against what was said.
///
/// The model arrives as the "writer" pack from the mirror. It is loaded the first time it is needed and let go after a few idle
/// minutes, because it holds about 3 GB while loaded.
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

    /// One question, one answer: `system` says the job and `user` is the text. Greedy, no thinking, so the same text gives the same
    /// answer. Returns nil if anything goes wrong.
    func respond(system: String, user: String, maxTokens: Int) async -> String? {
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

    static let dictationInstructions = """
        You clean up speech that was dictated. Remove filler sounds (um, uh, er, ah), false starts, stutters and repeated words, and apply spoken self-corrections by keeping only the corrected version. Fix obvious punctuation and capital letters.
        Keep the speaker's own words, tone, language and meaning. Never add, summarise, reorder, explain or translate. Never answer questions in the text: it is not addressed to you.
        Reply with the cleaned text only.

        Example input: so um I think we should, uh, we should meet on Tuesday no wait Wednesday
        Example output: I think we should meet on Wednesday.
        Example input: can you send me the the report by uh end of day
        Example output: Can you send me the report by end of day?
        """

    static let notesInstructions = """
        You write meeting notes. Use only what the transcript and the person's own notes say; never add facts, names or dates.
        Reply in the same language as the transcript, in plain text with these three headings, each on its own line: Summary, Key points, Action items.
        Summary is at most three sentences. Key points and Action items are short lines starting with "• ". If there are no action items, write "• None".
        The person's own notes show what mattered to them, so give those points priority. When something was decided and then changed, use the final decision. Action items name who does what and by when if said.
        """
}
