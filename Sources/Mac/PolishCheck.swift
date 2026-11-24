import Foundation

/// The safety check on polished dictation: the clean-up may take things out and nothing else.
///
/// The model is told to remove filler sounds, stutters, false starts and the first half of a spoken correction. This confirms that
/// is all it did. The cleaned words must be the said words in the same order, and every word that went missing has to be one of:
///  - a filler sound (um, uh, er, ah, hmm),
///  - a stutter (a word next to the same word),
///  - a restart (a few words, then the same sentence started again: "we should meet we should meet on Tuesday"),
///  - the part of a self-correction that was taken back ("Tuesday no wait Wednesday" keeps Wednesday).
/// Anything else that went missing, such as ", in return,", is a word the person said, so the polish is thrown away and the text
/// is typed as it was said.
enum PolishCheck {
    private static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhm", "er", "erm", "ah", "ahh", "hmm", "hm", "mm", "mmm", "eh"]
    private static let cues: Set<String> = ["no", "wait", "sorry", "mean", "actually", "rather", "scratch", "correction", "oops"]
    /// Words that may be dropped from the very start of the text (the model is allowed to take out a leading "so").
    private static let leadIns: Set<String> = ["so", "well", "okay", "ok", "basically", "anyway", "right"]
    /// Number words and units, which become digits and symbols when the text is tidied ("one thousand dollars" is "$1,000").
    private static let numberWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty",
        "ninety", "hundred", "thousand", "million", "billion", "and", "a", "point", "half", "quarter",
        "dollars", "dollar", "percent", "cents", "euros", "rupees", "pounds",
    ]
    private static let longest = 400

    static func words(_ s: String) -> [String] {
        s.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }.map { String($0).replacingOccurrences(of: "’", with: "'") }
    }

    static func faithful(_ out: String, to original: String) -> Bool {
        let a = words(original), b = words(out)
        guard !b.isEmpty, a.count <= longest, b.count <= a.count + 2 else { return false }

        // Which of the said words are still there, matched in order.
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept = [Bool](repeating: false, count: a.count)
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] { kept[i] = true; i += 1; j += 1 }
            else if table[i + 1][j] >= table[i][j + 1] { i += 1 } else { j += 1 }
        }
        // New words are allowed only a little (digits for number words, a corrected contraction).
        let matched = kept.filter { $0 }.count
        guard Double(b.count - matched) <= max(1, Double(b.count) * 0.15) else { return false }

        // Every run of missing words must be explained.
        let newDigits = b.contains { w in w.first?.isNumber == true && !a.contains(w) }
        var index = 0
        while index < a.count {
            guard !kept[index] else { index += 1; continue }
            var end = index
            while end < a.count, !kept[end] { end += 1 }
            let run = Array(a[index..<end])
            let before = index > 0 ? a[index - 1] : nil
            let after = end < a.count ? a[end] : nil
            if !explained(run, before: before, after: after, atStart: index == 0, newDigits: newDigits) { return false }
            index = end
        }
        return true
    }

    private static func explained(_ run: [String], before: String?, after: String?, atStart: Bool, newDigits: Bool) -> Bool {
        if run.allSatisfy({ fillers.contains($0) }) { return true }
        var rest = run.filter { !fillers.contains($0) }
        // A leading "so" or "well".
        if atStart, let first = rest.first, leadIns.contains(first) { rest.removeFirst() }
        if rest.isEmpty { return true }
        // Number words that turned into digits.
        if newDigits, rest.allSatisfy({ numberWords.contains($0) }) { return true }
        if rest.count <= 6 {
            // A stutter or a restart. Either the removed words start like what follows them ("we should meet we should meet"), or
            // they end like what came just before ("I want to I need to": the same removal read the other way round).
            if rest.first == after || rest.last == before { return true }
            // The same few words said twice in a row.
            if let before, rest.count == 1, rest[0] == before { return true }
        }
        // A spoken correction: a short run with a cue in it ("Tuesday no wait").
        if rest.count <= 8, rest.contains(where: { cues.contains($0) }) { return true }
        return false
    }
}
