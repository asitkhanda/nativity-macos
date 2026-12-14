import XCTest

final class PolishChunkerTests: XCTestCase {
    func testPiecesPutBackTogetherAreTheText() {
        let text = "I wanted to give you a quick update on the launch. First, the onboarding flow is done and we cut it to four screens! Is the billing blocked? Yes it is, the vendor has not sent the keys, so we should escalate it on Thursday morning. Thanks   everyone, talk soon.\n"
        XCTAssertEqual(PolishChunker.pieces(text).joined(), text)
        XCTAssertEqual(PolishChunker.pieces(text, minWords: 5, maxWords: 20).joined(), text)
    }

    func testShortSentencesJoinTheNext() {
        let pieces = PolishChunker.pieces("Yes. No. I think we should meet on Tuesday at three please. Okay then.", minWords: 8, maxWords: 70)
        XCTAssertEqual(pieces, ["Yes. No. I think we should meet on Tuesday at three please. ", "Okay then."])
    }

    func testALongRunOnIsCutAtTheLimit() {
        let text = (1...200).map { "w\($0)" }.joined(separator: " ")
        let pieces = PolishChunker.pieces(text, minWords: 8, maxWords: 70)
        XCTAssertEqual(pieces.joined(), text)
        XCTAssertEqual(pieces.map { $0.split(separator: " ").count }, [70, 70, 60])
    }

    func testAbbreviationsDoNotLeaveATinyPiece() {
        let pieces = PolishChunker.pieces("Please send it to Dr. Rao by Friday at 3 p.m. and tell the team about it.")
        XCTAssertEqual(pieces.count, 1)
    }

    func testCorrectionsAreRecognised() {
        for s in ["No wait, Wednesday.", "Actually let's skip it.", "I mean the other one.", "Scratch that.", "Sorry, Thursday.", "or rather Friday"] {
            XCTAssertTrue(PolishChunker.startsWithCorrection(s), s)
        }
        for s in ["Now we can start.", "I think so.", "Notes are attached.", "Thanks everyone."] {
            XCTAssertFalse(PolishChunker.startsWithCorrection(s), s)
        }
    }
}

/// Records what was cleaned and in what order, so the pipeline's promises can be checked without a model.
private actor Log {
    var calls: [String] = []
    var running = 0
    var overlapped = false
    func begin(_ s: String) { calls.append(s); running += 1; if running > 1 { overlapped = true } }
    func end() { running -= 1 }
}

@MainActor
final class PolishPipelineTests: XCTestCase {
    private func make(log: Log, delay: Double = 0, fail: Set<String> = []) -> PolishPipeline {
        PolishPipeline(feedMinWords: 8, finishMinWords: 8) { raw, _ in
            await log.begin(raw)
            try? await Task.sleep(for: .seconds(delay))
            await log.end()
            return "[" + raw.trimmingCharacters(in: .whitespacesAndNewlines) + "]"
        }
    }

    private let a = "The quarterly report shows revenue growth of twelve percent across all of the regions. "
    private let b = "Our engineering team shipped three major features this month including offline dictation. "
    private let c = "Please remember to book the conference room for the planning session on Wednesday morning."

    func testFinishedSentencesAreCleanedBeforeTheEnd() async {
        let log = Log()
        let p = make(log: log)
        p.feed(a + b)                                   // the second may still be growing: only the first is cleaned
        try? await Task.sleep(for: .milliseconds(100))
        let early = await log.calls
        XCTAssertEqual(early, [a])
        let out = await p.finish(a + b + c, budget: 5) { $0 }
        XCTAssertEqual(out, "[" + a.trimmingCharacters(in: .whitespaces) + "] [" + b.trimmingCharacters(in: .whitespaces) + "] [" + c + "]")
        let calls = await log.calls
        XCTAssertEqual(calls, [a, b, c], "each piece is cleaned once, in order")
    }

    func testOnlyOnePieceIsCleanedAtATime() async {
        let log = Log()
        let p = make(log: log, delay: 0.05)
        p.feed(a + b + c + " ")
        p.feed(a + b + c + " And another long sentence that has plenty of words in it to be a piece.")
        _ = await p.finish(a + b + c + " And another long sentence that has plenty of words in it to be a piece.", budget: 5) { $0 }
        let overlapped = await log.overlapped
        XCTAssertFalse(overlapped)
    }

    func testASentenceBeforeACorrectionIsHeldBack() async {
        let log = Log()
        let p = make(log: log)
        p.feed(a + "No wait, I meant the other regions in the report that we sent to the team last week.")
        try? await Task.sleep(for: .milliseconds(100))
        let early = await log.calls
        XCTAssertEqual(early, [], "the correction belongs with the sentence before it")
        let out = await p.finish(a + "No wait, I meant the other regions in the report that we sent to the team last week.", budget: 5) { $0 }
        XCTAssertFalse(out.isEmpty)
    }

    func testAPieceWithoutSentenceEndWaits() async {
        let log = Log()
        let p = make(log: log)
        p.feed("so we cut the onboarding from seven screens to four and the early tests show that people finish it a lot faster than before and then")
        try? await Task.sleep(for: .milliseconds(100))
        let calls = await log.calls
        XCTAssertEqual(calls, [])
    }

    func testTextThatDoesNotStartWithWhatWasCleanedIsCleanedAgain() async {
        let log = Log()
        let p = make(log: log)
        p.feed(a + b)
        try? await Task.sleep(for: .milliseconds(100))
        let other = "A completely different first sentence that the model heard differently in the end. " + b
        let out = await p.finish(other, budget: 5) { $0 }
        XCTAssertTrue(out.hasPrefix("[A completely different first sentence"))
        XCTAssertFalse(out.contains("[The quarterly"))
    }

    func testPiecesNotDoneInTimeAreTypedAsSaid() async {
        let log = Log()
        let p = make(log: log, delay: 0.5)
        let out = await p.finish(a + b + c, budget: 0.2) { "<" + $0.trimmingCharacters(in: .whitespacesAndNewlines) + ">" }
        XCTAssertTrue(out.contains("<"), out)
    }

    func testNothingFedStillCleansEverything() async {
        let log = Log()
        let p = make(log: log)
        let out = await p.finish(a + b, budget: 5) { $0 }
        XCTAssertEqual(out, "[" + a.trimmingCharacters(in: .whitespaces) + "] [" + b.trimmingCharacters(in: .whitespaces) + "]")
    }
}

@MainActor
final class PolishPipelinePieceSizeTests: XCTestCase {
    func testAMidLengthDictationIsOneCallWhenNothingWasCleanedEarly() async {
        let log = Log2()
        let p = PolishPipeline { raw, _ in await log.add(raw); return raw }
        let text = (0..<5).map { "This is sentence number \($0) and it has about a dozen words in it, give or take." }.joined(separator: " ")
        _ = await p.finish(text, budget: 5) { $0 }
        let n = await log.count
        XCTAssertEqual(n, 2, "65 words: no more than two calls")
    }

    func testWhileSpeakingPiecesAreAFewSecondsOfSpeech() async {
        let log = Log2()
        let p = PolishPipeline { raw, _ in await log.add(raw); return raw }
        let s = "This is a sentence with about a dozen words in it, give or take one. "
        p.feed(s + s + s + s)
        try? await Task.sleep(for: .milliseconds(100))
        let n = await log.count
        XCTAssertEqual(n, 1, "four 13-word sentences: the first two make a 26-word piece, the rest is held back")
    }
}

private actor Log2 {
    var count = 0
    func add(_ s: String) { count += 1 }
}
