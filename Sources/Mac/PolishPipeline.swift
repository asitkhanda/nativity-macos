import Foundation

/// Cuts dictated text into pieces the clean-up model can take one at a time. The pieces end at sentence ends, and put back together
/// they are exactly the text they were cut from (spaces included), so the part of a dictation that has already been cleaned can be
/// found again by its length.
enum PolishChunker {
    /// A piece of fewer words than this joins the one after it, so one-line corrections stay with what they correct.
    static let minWords = 8
    /// Apple's model takes about two seconds and then 0.024 s a word, and the clean-up gives up after five, so a piece stays well under that.
    static let maxWords = 70

    /// Marks that end a sentence: Latin, ellipsis, and the danda and double danda that Odia, Hindi, Bengali and other Indian scripts use.
    static let sentenceEnds: Set<Character> = [".", "?", "!", "…", "।", "॥"]

    /// True when `ch` can begin a sentence: a capital, a digit, or a letter of a script with no capitals (Odia, Devanagari, Bengali, Tamil...).
    /// A lowercase Latin letter does not ("3 p.m. and then" goes on).
    static func startsSentence(_ ch: Character) -> Bool {
        ch.isUppercase || ch.isNumber || (ch.isLetter && !ch.isLowercase)
    }

    static func pieces(_ text: String, minWords: Int = PolishChunker.minWords, maxWords: Int = PolishChunker.maxWords) -> [String] {
        var out: [String] = []
        var current = ""
        var words = 0
        var inWord = false
        var lastWasEnd = false
        for ch in text {
            // A new sentence starts at the first capital, digit or caseless-script letter after a sentence end and a space.
            if lastWasEnd, startsSentence(ch), words >= minWords {
                out.append(current); current = ""; words = 0
            }
            current.append(ch)
            if ch.isWhitespace { inWord = false } else {
                if !inWord { words += 1; inWord = true }
                lastWasEnd = sentenceEnds.contains(ch)
                continue
            }
            // Whitespace keeps `lastWasEnd` as it was: "end. Next" still counts as after a sentence end.
            if words >= maxWords, !lastWasEnd { out.append(current); current = ""; words = 0; lastWasEnd = false }
        }
        if !current.isEmpty {
            // A short leftover joins the piece before it, unless that one is already being cleaned (the caller decides by index).
            out.append(current)
        }
        // A spoken correction ("No wait, Thursday") is never left at the start of a piece: on its own the model cannot tell what it
        // corrects, and the sentence before it would be typed with the wrong word in it.
        var merged: [String] = []
        for piece in out {
            if !merged.isEmpty, startsWithCorrection(piece) { merged[merged.count - 1] += piece } else { merged.append(piece) }
        }
        return merged
    }

    /// First words of a spoken correction in Odia, Hindi and Bengali ("no", "wait", "I mean", "actually"). Written without a native review: a
    /// wrong entry only holds one piece back until the next arrives, it never changes the text. Have a speaker of each language check them.
    static let indicCorrectionCues: Set<String> = [
        "ନା", "ଅପେକ୍ଷା", "ମାନେ", "ଅର୍ଥାତ୍", "ଆଚ୍ଛା",            // Odia
        "नहीं", "रुको", "रुकिए", "मतलब", "दरअसल", "माफ़",       // Hindi
        "না", "দাঁড়াও", "মানে", "আসলে",                        // Bengali
    ]

    /// A piece cut into the units that can be cleaned on their own: a sentence, plus any sentences after it that begin with a spoken
    /// correction ("No wait, Thursday."), because that correction only makes sense next to what it corrects. Put back together they are
    /// exactly the piece.
    static func units(_ piece: String) -> [String] {
        var out: [String] = []
        for sentence in pieces(piece, minWords: 1, maxWords: .max) {
            if let last = out.last, startsWithCorrection(sentence) { out[out.count - 1] = last + sentence } else { out.append(sentence) }
        }
        return out
    }

    /// Groups `units` into what is sent to the model and what is left as said. A unit that `needs` cleaning is sent with at least
    /// `minUnits - 1` neighbours (the one before it, or the one after if it is first): Apple's model applies a spoken correction only
    /// when it sees some text before it, and sentences that touch are sent as one call. Put back together, the texts are the units.
    static func spans(_ units: [String], needs: [Bool], minUnits: Int = 2) -> [(text: String, send: Bool)] {
        var inSpan = [Bool](repeating: false, count: units.count)
        for i in units.indices where needs[i] {
            var lo = i, hi = i
            while hi - lo + 1 < minUnits {
                if lo > 0 { lo -= 1 } else if hi + 1 < units.count { hi += 1 } else { break }
            }
            for k in lo...hi { inSpan[k] = true }
        }
        var out: [(text: String, send: Bool)] = []
        for i in units.indices {
            if let last = out.last, last.send == inSpan[i] { out[out.count - 1].text += units[i] }
            else { out.append((units[i], inSpan[i])) }
        }
        return out
    }

    /// True when the text starts with a spoken correction ("no wait", "actually", "I mean"): it belongs with the sentence before it.
    static func startsWithCorrection(_ piece: String) -> Bool {
        let words = piece.lowercased().split { !$0.isLetter && $0 != "'" }.prefix(3).map(String.init)
        guard let first = words.first else { return false }
        if indicCorrectionCues.contains(first) { return true }
        if ["no", "wait", "actually", "sorry", "scratch", "never", "rather", "meant", "oops"].contains(first) { return true }
        return words.starts(with: ["i", "mean"]) || words.starts(with: ["i", "meant"]) || words.starts(with: ["or", "rather"])
    }
}

/// Cleans a dictation while it is still being spoken. The text that is already settled (it will not change) is cut into pieces, and each
/// complete piece is cleaned in the background, one after another. When the key is let go only what is left has to be cleaned, so the
/// wait stays about the same however long the person spoke.
///
/// It never changes what is typed beyond what cleaning a piece would: a piece is cleaned only when the next one has started and does not
/// begin with a correction ("no wait, Wednesday"), the finished text is checked to start with exactly what was cleaned, and if it does
/// not, everything is cleaned again from the start.
@MainActor
final class PolishPipeline {
    /// Tidies and cleans one piece of text, giving the model `timeout` seconds. It returns the piece as it should be typed, and never fails: a piece that cannot be cleaned is returned as said.
    typealias Clean = @Sendable (_ text: String, _ timeout: Double) async -> String

    private let clean: Clean
    private var jobs: [(raw: String, task: Task<String, Never>)] = []
    private var queued = 0                       // characters of the settled text already handed to a job
    private var tail: Task<String, Never>?       // the last job, so the next one waits for it: the model takes one at a time
    private var cancelled = false

    /// Pieces cleaned while the person is still speaking can be small, but each costs the model about two seconds however short it is, so they
    /// are kept to what is spoken in a few seconds; what is left at the end is cleaned in as few pieces as fit the model's time.
    private let feedMinWords: Int
    private let finishMinWords: Int

    init(feedMinWords: Int = 20, finishMinWords: Int = 40, clean: @escaping Clean) {
        self.feedMinWords = feedMinWords
        self.finishMinWords = finishMinWords
        self.clean = clean
    }

    private var queuedText: String { jobs.map(\.raw).joined() }

    /// `settled` only ever grows (it is the start of the final text). Call it as often as you like.
    func feed(_ settled: String) {
        guard !cancelled, settled.count > queued, settled.hasPrefix(queuedText) else { return }
        let rest = String(settled.dropFirst(queued))
        let pieces = PolishChunker.pieces(rest, minWords: feedMinWords)
        // The last piece may still be growing, and a piece followed by a correction is not final: keep both back.
        guard pieces.count > 1 else { return }
        for i in 0..<(pieces.count - 1) {
            if PolishChunker.startsWithCorrection(pieces[i + 1]) { break }
            // A piece without sentence-ending punctuation was cut at a pause, not at a sentence: wait for more of it.
            guard let end = pieces[i].trimmingCharacters(in: .whitespacesAndNewlines).last, PolishChunker.sentenceEnds.contains(end) else { break }
            enqueue(pieces[i], timeout: Self.speakingTimeout)
        }
    }

    /// A piece cleaned while the person is still speaking can take its time; one cleaned after the key is up is what they are waiting for.
    static let speakingTimeout = 15.0
    static let waitingTimeout = 5.0

    private func enqueue(_ raw: String, timeout: Double) {
        let previous = tail
        let clean = self.clean
        let task = Task.detached { () -> String in
            _ = await previous?.value
            if Task.isCancelled { return raw }
            return await clean(raw, timeout)
        }
        tail = task
        jobs.append((raw, task))
        queued += raw.count
    }

    /// The finished text, cleaned. Waits for the pieces still being cleaned, then cleans what is left, and gives up on whatever is not done
    /// within `budget` seconds (those pieces are typed as the clean function would have left them if it failed: as said).
    func finish(_ raw: String, budget: Double, fallback: @escaping @Sendable (String) -> String) async -> String {
        let deadline = Date().addingTimeInterval(budget)
        var results: [String] = []
        var rest = raw
        if !cancelled, raw.hasPrefix(queuedText) {
            rest = String(raw.dropFirst(queued))
        } else {
            // The text is not what was cleaned (a model that rewrote itself): clean it again from the start.
            for job in jobs { job.task.cancel() }
            jobs = []; queued = 0; tail = nil
        }
        #if DEBUG
        let t0 = Date()
        print("NVPIPE finish: \(jobs.count) pieces already queued, \(rest.split(separator: " ").count) words left to clean")
        defer { print("NVPIPE finish took \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        #endif
        for job in jobs { results.append(await value(of: job.task, raw: job.raw, deadline: deadline, fallback: fallback)) }
        #if DEBUG
        print("NVPIPE queued pieces done after \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        #endif
        // What is left, a piece at a time, each after the one before.
        for piece in PolishChunker.pieces(rest, minWords: finishMinWords) {
            if piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            enqueue(piece, timeout: Self.waitingTimeout)
            let job = jobs[jobs.count - 1]
            results.append(await value(of: job.task, raw: job.raw, deadline: deadline, fallback: fallback))
        }
        cancel()
        return results.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    func cancel() {
        cancelled = true
        for job in jobs { job.task.cancel() }
    }

    private func value(of task: Task<String, Never>, raw: String, deadline: Date, fallback: @escaping @Sendable (String) -> String) async -> String {
        let left = deadline.timeIntervalSinceNow
        if left <= 0 { task.cancel(); return fallback(raw) }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask { await task.value }
            group.addTask { try? await Task.sleep(for: .seconds(left)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            if first == nil { task.cancel() }
            return first ?? fallback(raw)
        }
    }
}
