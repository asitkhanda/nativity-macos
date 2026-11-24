import Foundation

/// One stretch of speech with its time. `speaker` stays nil until diarization has labelled it.
struct TranscriptSegment: Codable, Equatable, Identifiable {
    var id = UUID()
    var text: String
    /// Seconds from the start of the recording; nil when the engine gave no timing (online services, Shruti streaming).
    var start: Double?
    var end: Double?
    var speaker: String?
}

/// A finished recording's text, kept on the phone. No audio is saved.
struct SavedTranscript: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date()
    /// App language id, for example "or".
    var language: String
    /// Which engine produced it: "shruti", "indicconformer", "sravaani", "sarvam", "chariot".
    var engine: String
    var segments: [TranscriptSegment]
    /// Highlights picked from the transcript; empty until asked for.
    var highlights: [String] = []
    /// Translations by target language id; "en" is English.
    var translations: [String: String] = [:]
    /// A written summary and how it was made (see Summarizer.Method); nil until asked for.
    var summary: String?
    var summaryMethod: String?
    /// Meetings (Mac): "meeting" for notes taken in Meeting mode, nil for an ordinary recording.
    var kind: String?
    var title: String?
    /// What the person typed while the meeting was going on.
    var notes: String?
    /// The app the call was in, when it was known ("Zoom").
    var source: String?
    var seconds: Double?
    /// The notes written afterwards from the typed notes and the transcript, and how.
    var enhanced: String?

    var isMeeting: Bool { kind == "meeting" }
    var text: String { segments.map(\.text).joined(separator: "\n") }
}

/// Saves transcripts as one JSON file each in Application Support, readable only while the phone is unlocked.
final class TranscriptStore {
    static let shared = TranscriptStore()
    private let directory: URL

    init(directory: URL? = nil) {
        let base = directory ?? (try! FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)).appendingPathComponent("Transcripts", isDirectory: true)
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    private func url(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }

    func save(_ transcript: SavedTranscript) throws {
        // The default date encoding keeps the exact time; ISO 8601 would drop the fractions of a second.
        try JSONEncoder().encode(transcript).write(to: url(transcript.id), options: [.atomic, .completeFileProtection])
    }

    /// Newest first. A file that cannot be read is skipped, never fatal.
    func all() -> [SavedTranscript] {
        let dec = JSONDecoder()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? dec.decode(SavedTranscript.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    func delete(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }
}
