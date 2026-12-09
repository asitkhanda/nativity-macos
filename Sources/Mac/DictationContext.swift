import Foundation
import SwiftUI

/// What Smart clean-up has learned about the person, kept in a small file on this Mac: the names, product words and acronyms they
/// say often, and the apps they dictate into. It is read to tell the clean-up model how they write. It holds words, never whole
/// sentences, and is readable by this account only, out of backups. It can be looked through, trimmed and wiped on the Voice typing page.
@MainActor @Observable
final class DictationContext {
    static let shared = DictationContext()

    struct Term: Codable, Identifiable, Equatable {
        var word: String
        var count: Int
        var last: Date
        var id: String { word.lowercased() }
    }
    /// `seeded`: the history already on the Mac has been read once (optional so files from older versions still load).
    struct Stored: Codable { var terms: [Term] = []; var apps: [String: Int] = [:]; var seeded: Bool? }

    private(set) var terms: [Term]
    private(set) var apps: [String: Int]
    private var seeded: Bool
    /// A term is only passed on once it has been said this many times, so a one-off name is not mistaken for a habit.
    static let minimumCount = 2
    private static let maxTerms = LearnedBundle.maxTerms

    private init() {
        let stored = (try? JSONDecoder().decode(Stored.self, from: Data(contentsOf: Self.url))) ?? Stored()
        terms = stored.terms; apps = stored.apps; seeded = stored.seeded ?? false
    }

    /// The learned words worth telling the model about, most used first.
    func hints(limit: Int) -> [String] {
        terms.filter { $0.count >= Self.minimumCount }.sorted { ($0.count, $0.last) > ($1.count, $1.last) }.prefix(limit).map(\.word)
    }

    /// Reads a finished dictation and notes the words that look like names or technical terms: capitals in the middle of a word
    /// ("iOS", "SwiftUI"), acronyms, words with digits, and capitalised words that are not at the start of a sentence.
    func learn(from text: String, app: String?) {
        if let app, !app.isEmpty { apps[app, default: 0] += 1 }
        let found = LearnedBundle.candidateWords(in: text)
        guard !found.isEmpty else { save(); return }
        let now = Date()
        for word in found {
            if let i = terms.firstIndex(where: { $0.id == word.lowercased() }) { terms[i].count += 1; terms[i].last = now }
            else { terms.append(Term(word: word, count: 1, last: now)) }
        }
        if terms.count > Self.maxTerms {
            terms.sort { ($0.count, $0.last) > ($1.count, $1.last) }
            terms.removeLast(terms.count - Self.maxTerms)
        }
        save()
    }

    /// Adds what came from an exported file, keeping everything already here. See `LearnedBundle.merge`.
    func merge(_ incoming: LearnedBundle, dictionary: inout [DictionaryEntry]) -> LearnedBundle.Summary {
        var mine = terms.map { LearnedBundle.Term(word: $0.word, count: $0.count, last: $0.last) }
        var entries = dictionary.map { LearnedBundle.Entry(heard: $0.heard, write: $0.write) }
        let summary = LearnedBundle.merge(incoming, terms: &mine, apps: &apps, dictionary: &entries)
        terms = mine.map { Term(word: $0.word, count: $0.count, last: $0.last) }
        for e in entries where !dictionary.contains(where: { $0.heard.lowercased() == e.heard.lowercased() }) { dictionary.append(DictionaryEntry(heard: e.heard, write: e.write)) }
        save()
        return summary
    }

    /// Everything that can be carried to another Mac, as the person's dictionary plus what has been learned.
    func exportBundle(dictionary: [DictionaryEntry]) -> LearnedBundle {
        var bundle = LearnedBundle()
        bundle.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        bundle.terms = terms.map { LearnedBundle.Term(word: $0.word, count: $0.count, last: $0.last) }
        bundle.apps = apps
        bundle.dictionary = dictionary.map { LearnedBundle.Entry(heard: $0.heard, write: $0.write) }
        return bundle
    }

    /// Reads the dictations already on this Mac once, so learning starts from everything said so far instead of from nothing. It runs when
    /// Smart clean-up is on, and not again after that (so "Forget everything" stays forgotten). Counts take the higher of what is here and
    /// what the history shows, so a dictation that was already learned live is not counted twice.
    func seedFromHistoryIfNeeded(_ records: [DictationRecord], enabled: Bool) {
        guard enabled, !seeded else { return }
        seeded = true
        let english = records.filter { $0.language == "en" }.map { (text: $0.text, app: $0.app, date: $0.date) }
        guard !english.isEmpty else { save(); return }
        let learned = LearnedBundle.learnedFromHistory(english)
        for t in learned.terms {
            if let i = terms.firstIndex(where: { $0.id == t.word.lowercased() }) { terms[i].count = max(terms[i].count, t.count); terms[i].last = max(terms[i].last, t.last) }
            else { terms.append(Term(word: t.word, count: t.count, last: t.last)) }
        }
        for (app, n) in learned.apps { apps[app] = max(apps[app] ?? 0, n) }
        if terms.count > Self.maxTerms {
            terms.sort { ($0.count, $0.last) > ($1.count, $1.last) }
            terms.removeLast(terms.count - Self.maxTerms)
        }
        save()
    }

    func remove(_ term: Term) { terms.removeAll { $0.id == term.id }; save() }
    func clear() { terms = []; apps = [:]; save() }
    var learnedCount: Int { terms.filter { $0.count >= Self.minimumCount }.count }

    private static var url: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Nativity", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dictation-context.json")
    }

    private func save() {
        var url = Self.url
        try? JSONEncoder().encode(Stored(terms: terms, apps: apps, seeded: seeded)).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

/// The list of what has been learned, to look through and take things out of.
struct LearnedWordsSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let context = DictationContext.shared

    var body: some View {
        NvSheet(title: "What Nativity has learned", width: 440) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Names and technical words you say often. They are kept on this Mac, and only used to spell your words the way you do.")
                let shown = context.terms.sorted { ($0.count, $0.last) > ($1.count, $1.last) }
                if shown.isEmpty {
                    Text("Nothing yet. Words appear here as you dictate.")
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(shown) { term in
                                HStack {
                                    Text(term.word).foregroundStyle(Color.nvInk)
                                    Text(term.count >= DictationContext.minimumCount ? "\(term.count) times" : "seen once").foregroundStyle(Color.nvMuted)
                                    Spacer()
                                    Button("Remove") { context.remove(term) }.buttonStyle(.plain).foregroundStyle(Color.nvAccentText)
                                }
                                .padding(.vertical, 6)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
        } actions: {
            Button("Forget everything") { context.clear() }.buttonStyle(.glass(.danger)).disabled(context.terms.isEmpty)
            Button("Done") { dismiss() }.buttonStyle(.glass(.primary)).keyboardShortcut(.defaultAction)
        }
    }
}
