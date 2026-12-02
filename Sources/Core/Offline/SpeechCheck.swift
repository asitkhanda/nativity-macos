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
    /// Whispered or distant speech scores low with the detector, so dictation asks it with a lower bar.
    private static let quietOptions = VadOptions(threshold: 0.3, minSpeechMs: 120, minSilenceMs: 100, speechPadMs: 80)
    private static let leastSpeechSamples = 1600   // 0.1 s

    /// Lifts a quiet clip (a whisper, a far-away voice) so the detector and the speech model hear it clearly. A clip with no real
    /// signal in it, or one that is already loud, is left alone.
    static func lifted(_ pcm: [Float]) -> [Float] {
        var peak: Float = 0
        for v in pcm { peak = max(peak, abs(v)) }
        guard peak > 0.008, peak < 0.35 else { return pcm }
        let gain = min(16, 0.5 / peak)
        return pcm.map { max(-1, min(1, $0 * gain)) }
    }

    func hasSpeech(_ pcm: [Float], quiet: Bool = false) -> Bool {
        // A clip too short for the detector is left for the model.
        guard pcm.count >= 1024 else { return true }
        lock.lock(); defer { lock.unlock() }
        guard let session = loaded() else { return true }
        guard let segments = try? session.run(pcm, options: quiet ? Self.quietOptions : Self.options).segments else { return true }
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
