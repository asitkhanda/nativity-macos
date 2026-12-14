import Foundation

/// Cuts dictated text into pieces the clean-up model can take one at a time. The pieces end at sentence ends, and put back together
/// they are exactly the text they were cut from (spaces included), so the part of a dictation that has already been cleaned can be
/// found again by its length.
enum PolishChunker {
    /// A piece of fewer words than this joins the one after it, so one-line corrections stay with what they correct.
    static let minWords = 8
    /// Apple's model takes about two seconds and then 0.024 s a word, and the clean-up gives up after five, so a piece stays well under that.
    static let maxWords = 70

    static func pieces(_ text: String, minWords: Int = PolishChunker.minWords, maxWords: Int = PolishChunker.maxWords) -> [String] {
        var out: [String] = []
        var current = ""
        var words = 0
        var inWord = false
        var lastWasEnd = false
        for ch in text {
            // A new sentence starts at the first capital letter or digit after a sentence end and a space.
            // (A sentence starts with a capital or a digit: "3 p.m. and then" goes on.)
            if lastWasEnd, ch.isUppercase || ch.isNumber, words >= minWords {
                out.append(current); current = ""; words = 0
            }
            current.append(ch)
            if ch.isWhitespace { inWord = false } else {
                if !inWord { words += 1; inWord = true }
                lastWasEnd = ".?!…".contains(ch)
                continue
            }
            // Whitespace keeps `lastWasEnd` as it was: "end. Next" still counts as after a sentence end.
            if words >= maxWords, !lastWasEnd { out.append(current); current = ""; words = 0; lastWasEnd = false }
        }
        if !current.isEmpty {
            // A short leftover joins the piece before it, unless that one is already being cleaned (the caller decides by index).
            out.append(current)
        }
        return out
    }

    /// True when the text starts with a spoken correction ("no wait", "actually", "I mean"): it belongs with the sentence before it.
    static func startsWithCorrection(_ piece: String) -> Bool {
        let words = piece.lowercased().split { !$0.isLetter && $0 != "'" }.prefix(3).map(String.init)
        guard let first = words.first else { return false }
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
            guard let end = pieces[i].trimmingCharacters(in: .whitespacesAndNewlines).last, ".?!…".contains(end) else { break }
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
        for job in jobs { results.append(await value(of: job.task, raw: job.raw, deadline: deadline, fallback: fallback)) }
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
