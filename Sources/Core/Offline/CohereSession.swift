import Foundation

/// A Core ML model that turns a recording (16 kHz mono) into English words. Not thread-safe: use it from one queue.
protocol EnglishReader: AnyObject {
    func transcribe(_ audio: [Float]) throws -> String
}

extension CohereTranscriber: EnglishReader {}
extension ParakeetCoreML.Transcriber: EnglishReader {}

/// Keeps one of the Core ML English speech models (Cohere Nano or Parakeet) loaded between dictations, and loads it off the main thread.
/// It lets the model go after ten idle minutes and when the system asks for memory back.
final class CoreMLEnglishEngine: @unchecked Sendable {
    enum Kind { case cohere, parakeet }

    static let cohere = CoreMLEnglishEngine(.cohere)
    static let parakeet = CoreMLEnglishEngine(.parakeet)

    let kind: Kind

    /// Where the model is: the pack the app downloads, or for Cohere the folder the install script fills (`scripts/install-cohere-nano.sh`).
    var directory: URL {
        switch kind {
        case .cohere:
            #if DEBUG
            if let path = ProcessInfo.processInfo.environment["NV_COHERE_DIR"] { return URL(fileURLWithPath: path) }
            #endif
            if FeaturePack.cohere.isInstalled { return FeaturePack.cohere.directory }
            return OfflineModelStore.directory(CohereNano.folderName)
        case .parakeet:
            #if DEBUG
            if let path = ProcessInfo.processInfo.environment["NV_PARAKEET_DIR"] { return URL(fileURLWithPath: path) }
            #endif
            return FeaturePack.parakeet.directory
        }
    }
    var isInstalled: Bool {
        switch kind {
        case .cohere: CohereNano.isInstalled(in: directory)
        case .parakeet: ParakeetCoreML.isInstalled(in: directory)
        }
    }
    /// What the person is told when the model cannot start.
    var name: String { kind == .cohere ? "Cohere" : "Parakeet" }

    /// All model work happens on this one queue, so dictations are read in order and the model is never used from two places at once.
    let queue: DispatchQueue
    private var reader: EnglishReader?
    private var idleUnload: DispatchWorkItem?
    private var pressure: DispatchSourceMemoryPressure?
    private static let idleSeconds: Double = 600

    private init(_ kind: Kind) {
        self.kind = kind
        queue = DispatchQueue(label: "space.asit.nativity.english.\(kind == .cohere ? "cohere" : "parakeet")", qos: .userInitiated)
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in self?.unload() }
        source.resume()
        pressure = source
    }

    /// Loads (or reuses) the model. Calls `done` on the engine queue. The very first load on a Mac takes about half a minute while Core
    /// ships the model to the Neural Engine; later loads take a couple of seconds.
    func load(done: @escaping (Result<EnglishReader, Error>) -> Void) {
        queue.async {
            self.idleUnload?.cancel()
            if let reader = self.reader { done(.success(reader)); return }
            do {
                let loaded: EnglishReader = switch self.kind {
                case .cohere: try CohereTranscriber(directory: self.directory)
                case .parakeet: try ParakeetCoreML.Transcriber(directory: self.directory)
                }
                self.reader = loaded
                done(.success(loaded))
            } catch {
                done(.failure(error))
            }
        }
    }

    func preload() { load { _ in self.scheduleUnload() } }

    func scheduleUnload() {
        idleUnload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reader = nil }
        idleUnload = work
        queue.asyncAfter(deadline: .now() + Self.idleSeconds, execute: work)
    }

    func unload() { queue.async { self.idleUnload?.cancel(); self.reader = nil } }
}

/// English dictation read by a Core ML model (Cohere Nano or Parakeet): the audio is kept while the key is held and read whole when
/// it is let go; with live words on, the newest ten seconds are read every second as a draft for the pill.
final class CoreMLEnglishSession: SttSession {
    private let handlers: SttHandlers
    private let engine: CoreMLEnglishEngine
    private var closed = false           // main queue only
    private var transcriber: EnglishReader?   // engine queue only
    private var samples: [Float] = []    // engine queue only

    private let livePreview: Bool
    private var previewTimer: DispatchSourceTimer?   // engine queue only
    private var previewedUpTo = 0                    // engine queue only
    private var finishing = false                    // engine queue only
    private var finalReady = false                   // main queue only
    private var committedText = ""                   // engine queue only: what was read at pauses while the key was held
    private var committedUpTo = 0                    // engine queue only: the first sample not in `committedText`

    private static let previewWindow = sampleRate * 10
    private static let previewMinNew = sampleRate / 2
    private static let maxSamples = sampleRate * 60 * 20
    private static let minSamples = sampleRate * 3 / 10
    /// A recording is read in pieces at its pauses only once it is this long, so a short one is read whole, as before.
    private static let commitAfter = sampleRate * 8
    private static let pauseLength = sampleRate * 7 / 10
    private static let pauseKept = sampleRate * 3 / 10

    /// A long recording takes a while to read, and the first load of the day can be slow.
    var finishGrace: TimeInterval { 60 }

    init(engine: CoreMLEnglishEngine, handlers: SttHandlers, livePreview: Bool = false) {
        self.engine = engine
        self.handlers = handlers
        self.livePreview = livePreview
        engine.load { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let transcriber):
                self.transcriber = transcriber
                self.startPreview()
                DispatchQueue.main.async { if !self.closed { self.handlers.onStarted() } }
            case .failure(let error):
                DispatchQueue.main.async {
                    guard !self.closed else { return }
                    self.handlers.onError((error as? LocalizedError)?.errorDescription ?? "The \(engine.name) model could not start.")
                    self.closeNow()
                }
            }
        }
    }

    func sendAudio(_ pcm: Data) {
        let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        guard !floats.isEmpty else { return }
        engine.queue.async { [weak self] in
            guard let self else { return }
            let room = Self.maxSamples - self.samples.count
            if room > 0 { self.samples.append(contentsOf: floats.prefix(room)) }
        }
    }

    func finish() {
        engine.queue.async { [weak self] in
            guard let self else { return }
            self.finishing = true
            self.stopPreview()
            let committed = self.committedText
            let audio = Array(self.samples[min(self.committedUpTo, self.samples.count)...])
            self.samples = []
            guard let transcriber = self.transcriber, audio.count >= Self.minSamples || !committed.isEmpty else {
                DispatchQueue.main.async { self.closeNow() }
                return
            }
            // A recording with no speech in it must not be read: the model would make up words.
            let hasTail = audio.count >= Self.minSamples && SpeechCheck.shared.hasSpeech(audio)
            guard hasTail || !committed.isEmpty else {
                DispatchQueue.main.async { self.closeNow() }
                return
            }
            var text = ""
            var failure: String?
            do {
                let tail = hasTail ? try transcriber.transcribe(audio) : ""
                text = committed.isEmpty ? tail : (tail.isEmpty ? committed : committed + " " + tail)
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? "The \(engine.name) model could not read that."
            }
            self.transcriber = nil
            self.engine.scheduleUnload()
            DispatchQueue.main.async {
                guard !self.closed else { return }
                self.finalReady = true
                self.handlers.onPartial("")
                if let failure { self.handlers.onError(failure) } else if !text.isEmpty { self.handlers.onDelta(text + "\n") }
                self.closeNow()
            }
        }
    }

    func close() {
        engine.queue.async { [weak self] in self?.finishing = true; self?.stopPreview(); self?.samples = []; self?.committedText = ""; self?.transcriber = nil }
        DispatchQueue.main.async { self.closeNow() }
    }

    // MARK: Live words

    private func startPreview() {
        guard previewTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: engine.queue)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in self?.tick() }
        previewTimer = timer
        timer.resume()
    }

    private func stopPreview() { previewTimer?.cancel(); previewTimer = nil }

    private func tick() {
        guard !finishing else { return }
        commitAtPause()
        if livePreview { previewTick() }
    }

    /// Once the recording is long, a pause is a good place to read what came before it, so that is already done when the key is let go.
    /// The model is given the same audio it would have been given at the end (a stretch cut at a quiet moment), so the words do not change.
    private func commitAtPause() {
        guard let transcriber, samples.count - committedUpTo >= Self.commitAfter else { return }
        let quiet = Array(samples.suffix(Self.pauseLength))
        guard !SpeechCheck.shared.hasSpeech(quiet) else { return }
        let cut = samples.count - Self.pauseLength + Self.pauseKept
        let piece = Array(samples[committedUpTo..<cut])
        guard SpeechCheck.shared.hasSpeech(piece), let text = try? transcriber.transcribe(piece) else { return }   // a failed read is left for the end
        committedUpTo = cut
        if !text.isEmpty { committedText = committedText.isEmpty ? text : committedText + " " + text }
        let settled = committedText
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed, !self.finalReady else { return }
            self.handlers.onCommitted(settled)
        }
    }

    private func previewTick() {
        guard let transcriber, samples.count >= sampleRate, samples.count - previewedUpTo >= Self.previewMinNew else { return }
        previewedUpTo = samples.count
        let window = Array(samples.suffix(Self.previewWindow))
        guard SpeechCheck.shared.hasSpeech(window) else { return }
        guard let text = try? transcriber.transcribe(window), !text.isEmpty else { return }   // a draft that fails is skipped
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed, !self.finalReady else { return }
            self.handlers.onPartial(text)
        }
    }

    private func closeNow() {
        guard !closed else { return }
        closed = true
        handlers.onPartial("")
        handlers.onClose()
    }
}
