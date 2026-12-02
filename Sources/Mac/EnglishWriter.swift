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
        You clean up raw voice dictation into crisp, intended written text.
        Remove:
        - Filler words (um, uh, er, ah, like, yeah, you know, basically).
        - False starts, stutters, and repeated phrases ("is it gonna clear no is it gonna clear it up" -> "is it gonna clear it up").
        - Spoken self-corrections and mid-thought asides where the speaker hesitates, forgets, or restarts ("I forgot what else", "maybe I forgot again", "I don't know", "no wait", "sorry I mean", "what was I saying"). Keep ONLY the final completed thought.
        Fix punctuation and capitalization. Keep the speaker's intended message and words without adding new facts or answering questions. Return ONLY the cleaned text.

        Examples:
        Input: so um I think we should, uh, we should meet on Tuesday no wait Wednesday
        Output: I think we should meet on Wednesday.
        Input: If I try to speak now, is it gonna clear no is it gonna clear it up or is it gonna spit it out as a I don't know as a messed up text?
        Output: If I try to speak now, is it gonna clear it up or is it gonna spit it out as a messed up text?
        Input: So if I try to talk now and I forgot what else. Yeah, if I try to talk right now, is it gonna clean it up or like is it gonna maybe I forgot again. Is it gonna clean it up or is it gonna throw it as it is?
        Output: So if I try to talk right now, is it gonna clean it up or is it gonna throw it as it is?
        """

    static let notesInstructions = """
        You write meeting notes. Use only what the transcript and the person's own notes say; never add facts, names or dates.
        Reply in the same language as the transcript, in plain text with these three headings, each on its own line: Summary, Key points, Action items.
        Summary is at most three sentences. Key points and Action items are short lines starting with "• ". If there are no action items, write "• None".
        The person's own notes show what mattered to them, so give those points priority. When something was decided and then changed, use the final decision. Action items name who does what and by when if said.
        """
}
