import AVFoundation
import XCTest

final class CohereWindowTests: XCTestCase {
    func testPicksShortestWindowThatFits() throws {
        XCTAssertEqual(try CohereWindow(samples: 16_000).slots, 501)          // 1 s
        XCTAssertEqual(try CohereWindow(samples: 80_000).slots, 501)          // 5 s
        XCTAssertEqual(try CohereWindow(samples: 80_320).slots, 1501)         // just over 5 s
        XCTAssertEqual(try CohereWindow(samples: 240_000).slots, 1501)        // 15 s
        XCTAssertEqual(try CohereWindow(samples: 240_320).slots, 3501)
        XCTAssertEqual(try CohereWindow(samples: 560_000).slots, 3501)        // 35 s
    }

    func testEncoderFrames() throws {
        let w = try CohereWindow(samples: 160_000)    // 10 s = 1000 frames
        XCTAssertEqual(w.frames, 1000)
        XCTAssertEqual(w.validEncoder, 125)
        XCTAssertEqual(w.encoderSlots, 188)
    }

    func testRejectsTooShortAndTooLong() {
        XCTAssertThrowsError(try CohereWindow(samples: 319))
        XCTAssertThrowsError(try CohereWindow(samples: 560_001))
    }
}

final class CohereChunkerTests: XCTestCase {
    func testShortAudioIsOneChunk() {
        XCTAssertEqual(CohereChunker.split([Float](repeating: 0.1, count: 560_000)), [0..<560_000])
        XCTAssertEqual(CohereChunker.split([]), [])
    }

    func testLongAudioIsCutInsideTheSearchWindowAtTheQuietestPoint() {
        // 80 s of loud audio with a pause at 30.0 s, inside the last five seconds of the first 33 s.
        var audio = [Float](repeating: 0.5, count: 80 * 16_000)
        let pause = 30 * 16_000
        for i in pause..<(pause + 3_200) { audio[i] = 0 }
        let chunks = CohereChunker.split(audio)
        XCTAssertGreaterThan(chunks.count, 1)
        let firstCut = chunks[0].upperBound
        XCTAssertTrue((pause...(pause + 3_200)).contains(firstCut), "cut at \(firstCut)")
    }

    func testChunksCoverTheAudioWithoutGapsAndFitTheModel() {
        let audio = (0..<(200 * 16_000)).map { Float(sin(Double($0) / 50)) * 0.3 }
        let chunks = CohereChunker.split(audio)
        XCTAssertEqual(chunks.first?.lowerBound, 0)
        XCTAssertEqual(chunks.last?.upperBound, audio.count)
        for (a, b) in zip(chunks, chunks.dropFirst()) { XCTAssertEqual(a.upperBound, b.lowerBound) }
        for c in chunks {
            XCTAssertLessThanOrEqual(c.count, CohereNano.maxSamples)
            XCTAssertGreaterThanOrEqual(c.count, CohereNano.minSamples)
        }
    }
}

final class CohereInstallTests: XCTestCase {
    func testNotInstalledWhenFilesAreMissing() {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("cohere-\(UUID().uuidString)")
        XCTAssertFalse(CohereNano.isInstalled(in: empty))
    }
}

/// Reads real speech with the real model. Runs only when the model folder is given:
/// `TEST_RUNNER_NV_COHERE_DIR=<installed folder> TEST_RUNNER_NV_COHERE_AUDIO=<folder with short.wav, numbers.wav, long.wav>`.
final class CohereTranscriptionTests: XCTestCase {
    private static var transcriber: CohereTranscriber?

    private func directory() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["NV_COHERE_DIR"] else { throw XCTSkip("NV_COHERE_DIR is not set") }
        return URL(fileURLWithPath: path)
    }

    private func transcriber() throws -> CohereTranscriber {
        if let t = Self.transcriber { return t }
        let start = Date()
        let t = try CohereTranscriber(directory: try directory())
        print("COHERE load \(Date().timeIntervalSince(start)) s")
        Self.transcriber = t
        return t
    }

    private func audio(_ name: String) throws -> [Float] {
        guard let path = ProcessInfo.processInfo.environment["NV_COHERE_AUDIO"] else { throw XCTSkip("NV_COHERE_AUDIO is not set") }
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path).appendingPathComponent(name))
        let format = file.processingFormat
        XCTAssertEqual(format.sampleRate, 16_000); XCTAssertEqual(format.channelCount, 1)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private func run(_ name: String) throws -> String {
        let t = try transcriber()
        let samples = try audio(name)
        let start = Date()
        let text = try t.transcribe(samples)
        let took = Date().timeIntervalSince(start)
        print("COHERE \(name) \(Double(samples.count) / 16000) s of audio in \(took) s: \(text)")
        return text
    }

    func testShortSentence() throws {
        let text = try run("short.wav").lowercased()
        XCTAssertTrue(text.contains("meeting"), text)
        XCTAssertTrue(text.contains("tuesday"), text)
    }

    func testNumbersAndNames() throws {
        let text = try run("numbers.wav").lowercased()
        XCTAssertTrue(text.contains("invoice"), text)
        XCTAssertTrue(text.contains("friday"), text)
    }

    func testLongRecordingIsReadInPieces() throws {
        let text = try run("long.wav").lowercased()
        XCTAssertTrue(text.contains("quarterly report"), text)
        XCTAssertTrue(text.contains("privacy policy"), text)
        XCTAssertEqual(text.components(separatedBy: "conference room").count - 1, 3, text)
    }

    func testSilenceGivesNothing() throws {
        let t = try transcriber()
        XCTAssertEqual(try t.transcribe([Float](repeating: 0, count: 32_000)), "")
    }

    func testTooShortGivesNothing() throws {
        let t = try transcriber()
        XCTAssertEqual(try t.transcribe([Float](repeating: 0.1, count: 100)), "")
    }
}
