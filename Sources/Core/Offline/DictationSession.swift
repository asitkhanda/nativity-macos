import Foundation

/// Offline dictation in the Indian languages: the audio is kept while the key is held, and read when it is let go.
///
/// Dictation types its text once, at the end, so nothing is gained by reading while the person talks, and a lot is lost. The live
/// session reads short overlapping stretches and stitches their words together. Every seam is a place where a word can be dropped,
/// read twice or cut in half, and a sentence read in pieces loses the grammar that ties it together. These models read best when
/// they hear a whole sentence, so this reads the whole recording at once, like the English model does.
///
/// A long dictation is read in pieces of about twenty seconds, each cut at the quietest moment so no word is split. Pieces are read
/// while the person is still talking, so letting go of the key only waits for the last one.
final class OfflineDictationSession: SttSession {
    /// The two kinds of engine behind the Indian-language models, seen the same way.
    struct Reader {
        let queue: DispatchQueue
        /// Gets the model ready. Calls back on `queue`.
        let load: (@escaping (Error?) -> Void) -> Void
        /// Reads one stretch of audio. Runs on `queue`.
        let read: ([Float]) throws -> String
    }

    private let handlers: SttHandlers
    private let reader: Reader
    private var closed = false            // main queue only

    // Engine queue only.
    private var ready = false
    private var samples: [Float] = []
    private var readUpTo = 0              // samples before this have been read
    private var pieces: [String] = []
    private var failure: String?
    private var dropped = false

    var finishGrace: TimeInterval { 60 }

    private static let rate = 16000
    /// About twenty minutes. Past that the rest is not kept, so a recording left running cannot fill the memory.
    private static let maxSamples = rate * 60 * 20
    /// A recording shorter than this is a stray tap, not speech.
    private static let minSamples = rate * 3 / 10
    /// Long recordings are read in pieces no longer than this, cut at a pause found after `pieceMin`.
    private static let pieceMax = rate * 22
    private static let pieceMin = rate * 12

    init(reader: Reader, handlers: SttHandlers) {
        self.reader = reader
        self.handlers = handlers
        reader.load { [weak self] error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async {
                    guard !self.closed else { return }
                    self.handlers.onError((error as? LocalizedError)?.errorDescription ?? "The offline model could not start.")
                    self.closeNow()
                }
                return
            }
            self.ready = true
            DispatchQueue.main.async { if !self.closed { self.handlers.onStarted() } }
        }
    }

    func sendAudio(_ pcm: Data) {
        let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        guard !floats.isEmpty else { return }
        reader.queue.async { [weak self] in
            guard let self else { return }
            let room = Self.maxSamples - self.samples.count
            if room <= 0 { self.dropped = true; return }
            self.samples.append(contentsOf: floats.prefix(room))
            // A long dictation: read what is already complete, so the end is not a long wait.
            if self.ready, self.samples.count - self.readUpTo >= Self.pieceMax {
                let cut = Self.quietestPoint(in: self.samples, from: self.readUpTo + Self.pieceMin, to: self.readUpTo + Self.pieceMax)
                self.readPiece(upTo: cut)
            }
        }
    }

    func finish() {
        reader.queue.async { [weak self] in
            guard let self else { return }
            if self.ready, self.samples.count - self.readUpTo >= Self.minSamples { self.readPiece(upTo: self.samples.count) }
            let text = self.pieces.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let failure = self.failure
            self.samples = []; self.pieces = []; self.readUpTo = 0
            DispatchQueue.main.async {
                guard !self.closed else { return }
                if !text.isEmpty { self.handlers.onDelta(text + "\n") } else if let failure { self.handlers.onError(failure) }
                self.closeNow()
            }
        }
    }

    func close() {
        reader.queue.async { [weak self] in self?.samples = []; self?.pieces = [] }
        DispatchQueue.main.async { self.closeNow() }
    }

    /// Reads samples from `readUpTo` to `end`. Engine queue only.
    private func readPiece(upTo end: Int) {
        // Quiet speech is lifted first, so a whisper reaches the detector and the model at a usable level.
        let piece = SpeechCheck.lifted(Array(samples[readUpTo..<end]))
        readUpTo = end
        // A stretch with no speech in it (a held key in a quiet room) is not read: these models make up words for silence and noise.
        guard SpeechCheck.shared.hasSpeech(piece, quiet: true) else { return }
        do {
            let text = try reader.read(piece).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { pieces.append(text) }
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "The offline model could not read that."
        }
    }

    /// The start of the quietest fifth of a second between two points, where a cut cannot split a word.
    static func quietestPoint(in samples: [Float], from start: Int, to end: Int) -> Int {
        let frame = rate / 5, hop = rate / 50
        var best = end, bestEnergy = Float.greatestFiniteMagnitude
        var i = start
        while i + frame <= min(end, samples.count) {
            var energy: Float = 0
            for k in i..<(i + frame) { energy += samples[k] * samples[k] }
            if energy < bestEnergy { bestEnergy = energy; best = i + frame / 2 }
            i += hop
        }
        return min(best, samples.count)
    }

    private func closeNow() {
        guard !closed else { return }
        closed = true
        handlers.onClose()
    }
}

extension OfflineDictationSession.Reader {
    /// IndicConformer, IndicConformer XL and SraVaani.
    static func offline(package: OfflinePackage, language: String, directory: URL) -> Self {
        let engine = OfflineEngine.shared
        var decoder: SpeechDecoder?
        return Self(
            queue: engine.queue,
            load: { done in
                engine.load(package: package, language: language, directory: directory) { result in
                    switch result {
                    case .success(let d): decoder = d; done(nil)
                    case .failure(let e): done(e)
                    }
                }
            },
            read: { samples in
                guard let decoder else { throw OfflineError.badOutput("model not loaded") }
                return try decoder.transcribe(samples, language: language)
            })
    }

    /// Shruti, through the Cactus engine.
    static func lite(package: OfflinePackage, language: String, directory: URL) -> Self {
        let engine = LiteEngine.shared
        return Self(
            queue: engine.queue,
            load: { done in engine.load(package: package, directory: directory) { result in
                if case .failure(let e) = result { done(e) } else { done(nil) }
            } },
            read: { samples in engine.transcribeWhole(samples, language: language) })
    }
}
