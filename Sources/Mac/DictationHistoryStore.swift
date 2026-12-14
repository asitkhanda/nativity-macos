import Foundation

/// Where finished dictations are kept on this Mac (when history is on), and the rules for what is kept. `DictationController` holds
/// the list the pages show; this is only the file and the arithmetic.
enum DictationHistoryStore {
    /// The most dictations kept; the oldest go first.
    static let limit = 300

    static var defaultURL: URL {
        AppSupport.folder.appendingPathComponent("dictation-history.json")
    }

    static func load(from url: URL = defaultURL) -> [DictationRecord] {
        (try? JSONDecoder().decode([DictationRecord].self, from: Data(contentsOf: url))) ?? []
    }

    static func save(_ records: [DictationRecord], to location: URL = defaultURL) {
        var url = location
        try? JSONEncoder().encode(records).write(to: url, options: .atomic)
        // What was dictated can be private: readable by this account only, and kept out of Time Machine and other backups.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// The list with this dictation at the front, trimmed to `limit`.
    static func adding(_ record: DictationRecord, to records: [DictationRecord]) -> [DictationRecord] {
        Array(([record] + records).prefix(limit))
    }

    static func wordCount(_ text: String) -> Int { text.split { $0.isWhitespace }.count }
}
