import AVFoundation
import XCTest

final class ParakeetCoreMLTests: XCTestCase {
    func testNotInstalledWhenFilesAreMissing() {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("parakeet-empty-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        XCTAssertFalse(ParakeetCoreML.isInstalled(in: empty))
        XCTAssertThrowsError(try ParakeetCoreML.Transcriber(directory: empty))
    }

    func testShortAudioIsOneStretch() {
        let audio = [Float](repeating: 0.1, count: 10 * 16_000)
        XCTAssertEqual(ParakeetCoreML.Transcriber.cutPoints(audio), [0, audio.count])
    }

    func testLongAudioIsCutAtTheQuietestPointNearTheEndOfAWindow() {
        // 40 s of tone with a quiet gap at 13.5 s into each window's last three seconds.
        var audio = [Float](repeating: 0.3, count: 40 * 16_000)
        let quiet = 13 * 16_000 + 8_000
        for i in quiet..<(quiet + 1_600) { audio[i] = 0 }
        let cuts = ParakeetCoreML.Transcriber.cutPoints(audio)
        XCTAssertEqual(cuts.first, 0)
        XCTAssertEqual(cuts.last, audio.count)
        XCTAssertTrue(abs(cuts[1] - (quiet + 800)) <= 400, "first cut \(cuts[1]) is not in the quiet gap")
        for i in 1..<cuts.count { XCTAssertLessThanOrEqual(cuts[i] - cuts[i - 1], ParakeetCoreML.window) }
    }
}

/// Reads real speech with the real model. Runs only when the model folder is given:
/// `TEST_RUNNER_NV_PARAKEET_DIR=<installed folder> TEST_RUNNER_NV_PARAKEET_AUDIO=<folder with short.wav, numbers.wav, long.wav>` (16 kHz mono).
final class ParakeetTranscriptionTests: XCTestCase {
    private static var transcriber: ParakeetCoreML.Transcriber?

    private func transcriber() throws -> ParakeetCoreML.Transcriber {
        if let t = Self.transcriber { return t }
        guard let path = ProcessInfo.processInfo.environment["NV_PARAKEET_DIR"] else { throw XCTSkip("NV_PARAKEET_DIR is not set") }
        let start = Date()
        let t = try ParakeetCoreML.Transcriber(directory: URL(fileURLWithPath: path))
        print("PARAKEET load \(Date().timeIntervalSince(start)) s")
        Self.transcriber = t
        return t
    }

    private func run(_ name: String) throws -> String {
        guard let path = ProcessInfo.processInfo.environment["NV_PARAKEET_AUDIO"] else { throw XCTSkip("NV_PARAKEET_AUDIO is not set") }
        let t = try transcriber()
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path).appendingPathComponent(name))
        let format = file.processingFormat
        XCTAssertEqual(format.sampleRate, 16_000); XCTAssertEqual(format.channelCount, 1)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        let start = Date()
        let text = try t.transcribe(samples)
        print("PARAKEET \(name) \(Double(samples.count) / 16000) s of audio in \(Date().timeIntervalSince(start)) s: \(text)")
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
