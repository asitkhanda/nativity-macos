import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Writes the notes of a meeting after it ends, from what the person typed and what was said, as Granola does. With the Mac's
/// own language model it writes a summary, key points and action items. Without it, the key sentences are listed: only
/// words that were actually said.
enum MeetingNotes {
    struct Output { let text: String; let method: String; let note: String? }

    static func enhance(transcript: String, notes: String, language: String, title: String) async -> Output {
        let status = Summarizer.appleModelStatus
        if status.available, !(EnglishWriter.forced && EnglishWriter.canWrite(language)), Summarizer.appleModelSupports(languageCode: language), let text = await run(transcript: transcript, notes: notes, title: title) {
            return Output(text: text, method: Summarizer.Method.appleModel.rawValue, note: nil)
        }
        if EnglishWriter.canWrite(language), let text = await runWriter(transcript: transcript, notes: notes, title: title) {
            return Output(text: text, method: Summarizer.Method.appleModel.rawValue, note: "Written by the English notes model on this Mac.")
        }
        let picks = Highlights.pick(from: transcript)
        var parts: [String] = []
        let typed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { parts.append("Your notes\n" + typed) }
        if !picks.isEmpty { parts.append("Key points\n" + picks.map { "• " + $0 }.joined(separator: "\n")) }
        let why = status.available ? "The Mac's language model does not support this language, so these are the key sentences." : status.reason
        return Output(text: parts.joined(separator: "\n\n"), method: Summarizer.Method.highlights.rawValue, note: why)
    }

    private static func runWriter(transcript: String, notes: String, title: String) async -> String? {
        let typed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = "Meeting: \(title)\n\(typed.isEmpty ? "" : "My notes:\n\(typed.prefix(1500))\n\n")Transcript:\n\(transcript.prefix(9000))"
        return await EnglishWriter.shared.respond(system: EnglishWriter.notesInstructions, user: prompt, maxTokens: 700)
    }

    private static func run(transcript: String, notes: String, title: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let session = LanguageModelSession(instructions: """
                You write meeting notes. Use only what the transcript and the person's own notes say; never add facts, names or dates.
                Reply in the same language as the transcript, in plain text with these three headings, each on its own line: Summary, Key points, Action items.
                Summary is at most three sentences. Key points and Action items are short lines starting with "• ". If there are no action items, write "• None".
                The person's own notes show what mattered to them, so give those points priority.
                """)
            let typed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let prompt = "Meeting: \(title)\n\(typed.isEmpty ? "" : "My notes:\n\(typed.prefix(1500))\n\n")Transcript:\n\(transcript.prefix(9000))"
            if let r = try? await session.respond(to: prompt) {
                let s = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            }
        }
        #endif
        return nil
    }
}
