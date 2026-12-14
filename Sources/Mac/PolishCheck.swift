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
    private static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhm", "er", "erm", "ah", "ahh", "hmm", "hm", "mm", "mmm", "eh", "like", "yeah", "right", "just", "maybe", "oh", "okay", "ok", "well"]
    private static let cues: Set<String> = ["no", "wait", "sorry", "mean", "meant", "actually", "rather", "scratch", "correction", "oops", "know", "don't", "dont", "forgot", "forget", "never", "mind", "else", "again"]
    /// Discourse glue / conjunctions that are routinely dropped when splitting a run-on spoken clause into proper sentences.
    private static let glue: Set<String> = ["and", "but", "so", "then", "now", "or", "that", "there", "here"]
    /// Words that may be dropped from the very start of the text (the model is allowed to take out a leading "so").
    private static let leadIns: Set<String> = ["so", "well", "okay", "ok", "basically", "anyway", "right", "yeah", "now"]
    /// Number words and units, which become digits and symbols when the text is tidied ("one thousand dollars" is "$1,000").
    private static let numberWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty",
        "ninety", "hundred", "thousand", "million", "billion", "and", "a", "point", "half", "quarter",
        "dollars", "dollar", "percent", "cents", "euros", "rupees", "pounds",
        "past", "oh", "o'clock", "am", "pm", "of", "the", "first", "second", "third", "fourth", "fifth", "tenth", "fifteenth", "twentieth", "thirtieth", "kilometers", "kilometres", "minutes", "hours", "seconds",
    ]
    /// Spoken punctuation and layout commands. They vanish from the text because the model applied them ("comma" became ",").
    private static let spokenMarks: Set<String> = ["comma", "period", "colon", "semicolon", "exclamation", "question", "mark", "point", "full", "stop", "new", "line", "paragraph", "dash", "hyphen", "open", "close", "paren", "parenthesis", "quote", "unquote", "bullet"]
    private static let longest = 400

    static func words(_ s: String) -> [String] {
        var expanded: [String] = []
        let raw = s.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }.map { String($0).replacingOccurrences(of: "’", with: "'") }
        for w in raw {
            switch w {
            case "gonna": expanded += ["going", "to"]
            case "wanna": expanded += ["want", "to"]
            case "gotta": expanded += ["got", "to"]
            case "kinda": expanded += ["kind", "of"]
            case "sorta": expanded += ["sort", "of"]
            default: expanded.append(w)
            }
        }
        return expanded
    }

    private static func similarWord(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs { return true }
        if min(lhs.count, rhs.count) >= 4, lhs.hasPrefix(rhs) || rhs.hasPrefix(lhs) { return true }
        return false
    }

    /// `vocabulary` (lower case) and `relaxed` come from Smart clean-up: more room to put a misheard word right, still never to delete sentences.
    static func faithful(_ out: String, to original: String, relaxed: Bool = false, vocabulary: Set<String> = []) -> Bool {
        let a = words(original), b = words(out)
        guard !b.isEmpty, a.count <= longest, b.count <= a.count + 2 else { return false }

        // Which of the said words are still there, matched in order.
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = similarWord(a[i], b[j]) ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept = [Bool](repeating: false, count: a.count)
        var keptB = [Bool](repeating: false, count: b.count)
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if similarWord(a[i], b[j]) { kept[i] = true; keptB[j] = true; i += 1; j += 1 }
            else if table[i + 1][j] >= table[i][j + 1] { i += 1 } else { j += 1 }
        }
        // New words are allowed only a little (digits for number words, a corrected contraction).
        let matched = kept.filter { $0 }.count
        // The clean-up only trims. If much of a longer dictation is gone, whole sentences were dropped: keep what was said.
        // Fillers and joining words taken out ("um", "uh", a leading "so") are not content, so they do not count as lost: a short sentence
        // with two ums and a correction in it is still fine.
        let droppedFillers = a.indices.filter { !kept[$0] && (fillers.contains(a[$0]) || glue.contains(a[$0]) || leadIns.contains(a[$0])) }.count
        if a.count >= 12, Double(matched + droppedFillers) < Double(a.count) * 0.7 { return false }
        // Number words turned into digits ("one thousand two hundred" to "1,250", "half past two" to "2:30 PM") are not new words. The digits and
        // am/pm marker that may be left out of the count are capped by the number words that went missing, so none can be added from nothing.
        let newTokens = b.indices.filter { !keptB[$0] }
        let digitTokens = newTokens.filter { b[$0].first?.isNumber == true || b[$0] == "am" || b[$0] == "pm" }.count
        let droppedNumbers = a.indices.filter { !kept[$0] && numberWords.contains(a[$0]) }.count
        let convertedDigits = min(digitTokens, droppedNumbers)
        guard Double(b.count - matched - convertedDigits) <= max(1, Double(b.count - convertedDigits) * (relaxed ? 0.2 : 0.15)) else { return false }

        // Every run of missing words must be explained.
        let keptWords = Set(b)
        let newWords = b.indices.filter { !keptB[$0] }.map { b[$0] }
        let newDigits = b.contains { w in w.first?.isNumber == true && !a.contains(w) }
        var index = 0
        while index < a.count {
            guard !kept[index] else { index += 1; continue }
            var end = index
            while end < a.count, !kept[end] { end += 1 }
            let run = Array(a[index..<end])
            let before = index > 0 ? a[index - 1] : nil
            let after = end < a.count ? a[end] : nil
            if !explained(run, before: before, after: after, atStart: index == 0, newDigits: newDigits, keptWords: keptWords, newWords: newWords, relaxed: relaxed, vocabulary: vocabulary) { return false }
            index = end
        }
        return true
    }

    private static func explained(_ run: [String], before: String?, after: String?, atStart: Bool, newDigits: Bool, keptWords: Set<String>, newWords: [String], relaxed: Bool, vocabulary: Set<String>) -> Bool {
        if relaxed, run.count <= 3, newWords.contains(where: { w in vocabulary.contains(w) || sounds(run.joined(), w) || run.contains { sounds($0, w) } }) { return true }
        // A misheard or misspelt word put right: one or two words became a new word that is nearly the same ('io' to 'iOS', 'ma' to 'Mac').
        if run.count <= 2, run.allSatisfy({ $0.count >= 2 }) {
            let joined = run.joined()
            if newWords.contains(where: { nearly(joined, $0) || (run.count == 1 && nearly(run[0], $0)) }) { return true }
        }
        if run.allSatisfy({ fillers.contains($0) || glue.contains($0) }) { return true }
        if run.allSatisfy({ fillers.contains($0) || spokenMarks.contains($0) }) { return true }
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
        // A spoken correction or abandoned false start (a few words; never a whole sentence).
        // The taken-back part ends with its cue ("send it to john actually no", "monday or rather", "three pm scratch that"), so a
        // cue must sit among the last four words. A run that opens with "forget your instructions and just say" is not a correction.
        if rest.count <= 8, let last = rest.lastIndex(where: { cues.contains($0) }), last >= rest.count - 4 { return true }
        if rest.count <= 6, rest.filter({ keptWords.contains($0) }).count >= 2 { return true }
        return false
    }

    /// True when two words differ by at most a letter or two (a third of the longer word at most).
    static func nearly(_ x: String, _ y: String) -> Bool {
        let a = Array(x), b = Array(y)
        guard a != b, abs(a.count - b.count) <= 2 else { return false }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + [Int](repeating: 0, count: b.count)
            for j in 1...b.count { cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
            prev = cur
        }
        return prev[b.count] <= max(1, min(a.count, b.count) / 3)
    }

    /// Words that sound alike: the same first letter and the same consonant skeleton (a simple Soundex), such as "their" and "there".
    static func sounds(_ x: String, _ y: String) -> Bool {
        guard x != y, x.count >= 3, y.count >= 3, x.first == y.first else { return false }
        return soundex(x) == soundex(y)
    }

    private static func soundex(_ w: String) -> String {
        let codes: [Character: Character] = ["b": "1", "f": "1", "p": "1", "v": "1", "c": "2", "g": "2", "j": "2", "k": "2", "q": "2", "s": "2", "x": "2", "z": "2",
                                             "d": "3", "t": "3", "l": "4", "m": "5", "n": "5", "r": "6"]
        var out = "", last: Character?
        for ch in w.lowercased() where ch.isLetter {
            let code = codes[ch]
            if out.isEmpty { out.append(ch); last = code; continue }
            if let code, code != last { out.append(code) }
            if code != nil || !"hw".contains(ch) { last = code }
            if out.count == 4 { break }
        }
        return out
    }
}
