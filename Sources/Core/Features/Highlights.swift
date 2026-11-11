import Foundation

/// A short summary made by picking the most representative sentences of the transcript. It works in every language because it
/// never writes new text: it only selects sentences the speaker actually said, in their original order. That also means it cannot invent facts.
enum Highlights {
    /// Sentences from `text`, in their original order. Returns an empty list for text too short to summarise.
    static func pick(from text: String, maxSentences: Int = 5) -> [String] {
        let sentences = toLines(text)
        guard sentences.count >= 3 else { return [] }

        func words(_ s: String) -> [String] {
            s.lowercased().unicodeScalars
                .split { !CharacterSet.letters.union(.nonBaseCharacters).contains($0) }
                .map { String(String.UnicodeScalarView($0)) }
                .filter { $0.count > 2 }
        }
        let tokens = sentences.map(words)
        var frequency: [String: Int] = [:]
        for t in tokens { for w in t { frequency[w, default: 0] += 1 } }

        // A word that appears once says nothing about the topic; repeated words are what the talk is about.
        let scores: [Double] = tokens.map { t in
            guard !t.isEmpty else { return 0 }
            let sum = t.reduce(0) { $0 + (frequency[$1]! > 1 ? Double(frequency[$1]!) : 0) }
            return sum / Double(t.count).squareRoot()
        }
        let k = max(1, min(maxSentences, sentences.count / 4))
        let top = scores.enumerated().sorted { $0.element > $1.element }.prefix(k).map(\.offset).sorted()
        return top.map { sentences[$0] }
    }
}
