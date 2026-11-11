import Foundation

/// Cuts a continuous stream of microphone audio into phrases, so each can be read as soon as the speaker pauses.
///
/// The offline models read a whole phrase at a time. This is a simple loudness-based detector: it learns how quiet the room
/// is, treats clearly louder audio as speech, and ends a phrase after a short pause (or when it grows too long).
final class SpeechSegmenter {
    private let chunkSeconds = 0.1
    private let preRoll = 3            // chunks kept from before speech is noticed, so the first sound is not clipped
    private let endSilence = 6         // chunks of quiet (0.6 s) that end a phrase
    private let maxChunks = 150        // 15 s: a phrase is cut here even if the speaker has not paused
    private let minSpeechChunks = 4    // ignore blips shorter than 0.4 s of speech

    private var noiseFloor: Float = 0.004
    private var recent: [[Float]] = []
    private var current: [[Float]] = []
    private var speechChunks = 0
    private var quietRun = 0
    private var inSpeech = false

    /// Feeds one 100 ms chunk. Returns a finished phrase when one ends.
    func feed(_ chunk: [Float]) -> [Float]? {
        let level = Self.rms(chunk)
        let startLevel = max(0.012, noiseFloor * 3.5)
        let keepLevel = max(0.007, noiseFloor * 2)

        if !inSpeech {
            // Learn the room's quiet level from audio that is clearly not speech.
            if level < startLevel { noiseFloor = noiseFloor * 0.95 + level * 0.05 }
            recent.append(chunk)
            if recent.count > preRoll { recent.removeFirst() }
            if level >= startLevel {
                inSpeech = true
                current = recent
                recent = []
                speechChunks = 1
                quietRun = 0
            }
            return nil
        }

        current.append(chunk)
        if level >= keepLevel { speechChunks += 1; quietRun = 0 } else { quietRun += 1 }
        if quietRun >= endSilence || current.count >= maxChunks { return finishPhrase() }
        return nil
    }

    /// Ends the current phrase now, for when the speaker stops recording.
    func flush() -> [Float]? { inSpeech ? finishPhrase() : nil }

    private func finishPhrase() -> [Float]? {
        // Drop most of the trailing silence, but leave a little so the last word is not cut off.
        var chunks = current
        let trim = max(0, min(quietRun, endSilence) - 2)
        if trim > 0, chunks.count > trim { chunks.removeLast(trim) }
        let enough = speechChunks >= minSpeechChunks
        reset()
        return enough ? chunks.flatMap { $0 } : nil
    }

    private func reset() {
        inSpeech = false
        current = []
        recent = []
        speechChunks = 0
        quietRun = 0
    }

    private static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        var sum: Float = 0
        for v in x { sum += v * v }
        return (sum / Float(x.count)).squareRoot()
    }
}
