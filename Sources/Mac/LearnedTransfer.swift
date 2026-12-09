import Foundation

/// What Nativity has learned, as one small file a person can carry to another Mac. Everything stays on the Mac it was learned on, so a
/// new Mac starts empty; exporting here and importing there gives it the same start.
///
/// The file holds: the personal dictionary, the names and technical words learned from dictation (with how often each was said), and
/// the names of the apps dictated into (with counts). It holds no sentences, no audio and no history.
///
/// A file is untrusted input: it may have been edited, or come from someone else. Learned words and dictionary entries are handed to
/// the clean-up model inside its prompt, so `decode` keeps only entries that look like words, and drops anything that could carry markup
/// or a line break. Pure Foundation, so it can be tested on its own (`benchmarks/english-dictation/tools/learned-test.swift`).
struct LearnedBundle: Codable, Equatable {
    static let format = "nativity-learned"
    static let currentVersion = 1
    /// A file larger than this is not ours: a real one is a few kilobytes.
    static let maxBytes = 1_000_000
    static let maxTerms = 200
    static let maxApps = 100
    static let maxDictionary = 500

    var format = LearnedBundle.format
    var version = LearnedBundle.currentVersion
    var exportedAt = Date()
    var appVersion: String?
    var terms: [Term] = []
    var apps: [String: Int] = [:]
    var dictionary: [Entry] = []

    struct Term: Codable, Equatable { var word: String; var count: Int; var last: Date }
    struct Entry: Codable, Equatable { var heard: String; var write: String }

    enum Failure: Error, LocalizedError, Equatable {
        case tooBig, unreadable, notNativity, newer
        var errorDescription: String? {
            switch self {
            case .tooBig: "That file is too big to be one Nativity made."
            case .unreadable: "That file could not be read."
            case .notNativity: "That is not a file Nativity made."
            case .newer: "That file comes from a newer version of Nativity. Update Nativity, then try again."
            }
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Reads and cleans a file. Throws if it is not a Nativity file; otherwise returns only the entries that passed the checks.
    static func decode(_ data: Data, now: Date = Date()) throws -> LearnedBundle {
        guard data.count <= maxBytes else { throw Failure.tooBig }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let raw = try? decoder.decode(LearnedBundle.self, from: data) else { throw Failure.unreadable }
        guard raw.format == format else { throw Failure.notNativity }
        guard raw.version <= currentVersion else { throw Failure.newer }

        var out = LearnedBundle()
        out.exportedAt = min(raw.exportedAt, now)
        out.appVersion = raw.appVersion.flatMap { $0.count <= 20 ? $0 : nil }

        var terms: [String: Term] = [:]
        for t in raw.terms {
            let word = t.word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isWord(word) else { continue }
            let clean = Term(word: word, count: min(max(t.count, 1), 100_000), last: min(t.last, now))
            if let have = terms[word.lowercased()], have.count >= clean.count { continue }
            terms[word.lowercased()] = clean
        }
        out.terms = Array(terms.values.sorted { ($0.count, $0.last) > ($1.count, $1.last) }.prefix(maxTerms))

        var apps: [String: Int] = [:]
        for (name, count) in raw.apps {
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isLabel(n, limit: 80) else { continue }
            apps[n] = min(max(count, 1), 1_000_000)
        }
        out.apps = Dictionary(uniqueKeysWithValues: apps.sorted { $0.value > $1.value }.prefix(maxApps).map { ($0.key, $0.value) })

        var seen = Set<String>(), entries: [Entry] = []
        for e in raw.dictionary {
            let heard = e.heard.trimmingCharacters(in: .whitespacesAndNewlines), write = e.write.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isLabel(heard, limit: 80), isLabel(write, limit: 80) else { continue }
            guard seen.insert(heard.lowercased() + "\u{0}" + write).inserted else { continue }
            entries.append(Entry(heard: heard, write: write))
            if entries.count == maxDictionary { break }
        }
        out.dictionary = entries
        return out
    }

    /// A learned word: the same shape `DictationContext.learn` produces (letters and digits, starting with a plain letter or digit).
    static func isWord(_ s: String) -> Bool {
        guard (2...40).contains(s.count), s.first?.isASCII == true else { return false }
        return s.allSatisfy { $0.isLetter || $0.isNumber }
    }

    /// An app name or a dictionary phrase: short, one line, and none of the characters that could close or open a tag in the prompt.
    static func isLabel(_ s: String, limit: Int) -> Bool {
        guard !s.isEmpty, s.count <= limit else { return false }
        return s.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) && $0 != "<" && $0 != ">" }
    }

    /// What was added when this bundle was merged into the Mac's own, for the message the person sees.
    struct Summary: Equatable { var words = 0, apps = 0, dictionary = 0, skipped = 0 }

    /// Merges `incoming` into a person's current data without losing anything they have: a word keeps its higher count and later date, an
    /// app keeps its higher count, and a dictionary entry is added only when its "heard" text is not already in the dictionary (their own
    /// spelling wins).
    static func merge(_ incoming: LearnedBundle, terms: inout [Term], apps: inout [String: Int], dictionary: inout [Entry]) -> Summary {
        var s = Summary()
        for t in incoming.terms {
            if let i = terms.firstIndex(where: { $0.word.lowercased() == t.word.lowercased() }) {
                terms[i].count = max(terms[i].count, t.count); terms[i].last = max(terms[i].last, t.last)
            } else { terms.append(t); s.words += 1 }
        }
        if terms.count > maxTerms {
            terms.sort { ($0.count, $0.last) > ($1.count, $1.last) }
            terms.removeLast(terms.count - maxTerms)
        }
        for (name, count) in incoming.apps {
            if let have = apps[name] { apps[name] = max(have, count) } else { apps[name] = count; s.apps += 1 }
        }
        for e in incoming.dictionary {
            if dictionary.contains(where: { $0.heard.lowercased() == e.heard.lowercased() }) { s.skipped += 1 } else { dictionary.append(e); s.dictionary += 1 }
        }
        return s
    }

    // MARK: What counts as worth learning

    /// The words in a dictation that look like names or technical terms: capitals inside a word ("iOS", "SwiftUI"), short all-capital
    /// acronyms, words with digits, and capitalised words that are not at the start of a sentence ("Priya", "Friday"). Ordinary words
    /// are never learned. This is the rule Smart clean-up has always used, here so it can be tested and reused for the history.
    static func candidateWords(in text: String) -> Set<String> {
        var atStart = true
        var found = Set<String>()
        for raw in text.split(separator: " ", omittingEmptySubsequences: true) {
            let word = raw.trimmingCharacters(in: .punctuationCharacters)
            defer { if let last = raw.last { atStart = ".?!\n".contains(last) } }
            guard word.count >= 2, word.allSatisfy({ $0.isLetter || $0.isNumber }), word.first?.isASCII == true else { continue }
            let upper = word.filter(\.isUppercase).count
            let looksTechnical = (upper >= 1 && word.dropFirst().contains(where: \.isUppercase)) || word.contains(where: \.isNumber)
            let acronym = word.count >= 2 && upper == word.count && word.count <= 6 && word != "I"
            let name = !atStart && word.first!.isUppercase && upper == 1 && word != "I" && word.count >= 3
            if looksTechnical || acronym || name { found.insert(word) }
        }
        return found
    }

    /// What the dictations already on this Mac would have taught Nativity, counted the same way as live learning: one count per dictation
    /// for each word and for the app it was typed into. English dictations only.
    static func learnedFromHistory(_ records: [(text: String, app: String?, date: Date)]) -> (terms: [Term], apps: [String: Int]) {
        var counts: [String: (word: String, count: Int, last: Date)] = [:]
        var apps: [String: Int] = [:]
        for r in records.sorted(by: { $0.date < $1.date }) {
            if let app = r.app, !app.isEmpty { apps[app, default: 0] += 1 }
            for word in candidateWords(in: r.text) {
                let key = word.lowercased()
                if let have = counts[key] { counts[key] = (have.word, have.count + 1, max(have.last, r.date)) }
                else { counts[key] = (word, 1, r.date) }
            }
        }
        let terms = counts.values.map { Term(word: $0.word, count: $0.count, last: $0.last) }
            .sorted { ($0.count, $0.last) > ($1.count, $1.last) }
        return (Array(terms.prefix(maxTerms)), apps)
    }
}
