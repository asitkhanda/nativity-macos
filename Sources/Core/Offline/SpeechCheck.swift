import Foundation
import TranscribeCpp

/// Asks whether a stretch of audio holds speech at all, before a model is made to read it.
///
/// The Indian-language models write something for almost any sound they are given: in tests a ringing tone, low thumps and keyboard
/// clatter each came out as made-up words. This uses Silero VAD (MIT, a 1.2 MB neural voice detector, run by transcribe.cpp), which
/// found no speech in any of those sounds. It is bundled with the app. If it cannot be loaded or fails, it says "yes, speech", so the
/// worst it can do is nothing.
final class SpeechCheck: @unchecked Sendable {
    static let shared = SpeechCheck()

    private let lock = NSLock()
    private var model: Model?
    private var session: VadSession?
    private var gaveUp = false

    /// Short words ("हाँ") must not be mistaken for noise, so even a very short stretch of speech counts.
    private static let options = VadOptions(threshold: 0.5, minSpeechMs: 120, minSilenceMs: 100, speechPadMs: 60)
    private static let leastSpeechSamples = 1600   // 0.1 s

    func hasSpeech(_ pcm: [Float]) -> Bool {
        // A clip too short for the detector is left for the model.
        guard pcm.count >= 1024 else { return true }
        lock.lock(); defer { lock.unlock() }
        guard let session = loaded() else { return true }
        guard let segments = try? session.run(pcm, options: Self.options).segments else { return true }
        return segments.reduce(0) { $0 + Int($1.endSample - $1.startSample) } >= Self.leastSpeechSamples
    }

    private func loaded() -> VadSession? {
        if let session { return session }
        guard !gaveUp, let url = Bundle.main.url(forResource: "silero-vad-v6.2-F32", withExtension: "gguf") else { gaveUp = true; return nil }
        do {
            let loadedModel = try Model(path: url.path)
            let loadedSession = try loadedModel.vadSession()
            model = loadedModel; session = loadedSession
            return loadedSession
        } catch {
            gaveUp = true
            return nil
        }
    }
}
