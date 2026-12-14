import Foundation

/// Keeps the Cohere Nano model loaded between dictations, and loads it off the main thread. Like `EnglishEngine`, it lets the model go
/// after ten idle minutes and when the system asks for memory back.
final class CohereEngine: @unchecked Sendable {
    static let shared = CohereEngine()

    /// Where the install script puts the files (see `scripts/install-cohere-nano.sh`).
    static var directory: URL {
        #if DEBUG
        if let path = ProcessInfo.processInfo.environment["NV_COHERE_DIR"] { return URL(fileURLWithPath: path) }
        #endif
        return OfflineModelStore.directory(CohereNano.folderName)
    }
    static var isInstalled: Bool { CohereNano.isInstalled(in: directory) }

    /// All model work happens on this one queue, so dictations are read in order and the model is never used from two places at once.
    let queue = DispatchQueue(label: "space.asit.nativity.cohere", qos: .userInitiated)
    private var transcriber: CohereTranscriber?
    private var idleUnload: DispatchWorkItem?
    private var pressure: DispatchSourceMemoryPressure?
    private static let idleSeconds: Double = 600

    private init() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in self?.unload() }
        source.resume()
        pressure = source
    }

    /// Loads (or reuses) the model. Calls `done` on the engine queue. The very first load on a Mac takes about half a minute while Core
    /// ships the model to the Neural Engine; later loads take a couple of seconds.
    func load(done: @escaping (Result<CohereTranscriber, Error>) -> Void) {
        queue.async {
            self.idleUnload?.cancel()
            if let transcriber = self.transcriber { done(.success(transcriber)); return }
            do {
                let loaded = try CohereTranscriber(directory: Self.directory)
                self.transcriber = loaded
                done(.success(loaded))
            } catch {
                done(.failure(error))
            }
        }
    }

    func preload() { load { _ in self.scheduleUnload() } }

    func scheduleUnload() {
        idleUnload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.transcriber = nil }
        idleUnload = work
        queue.asyncAfter(deadline: .now() + Self.idleSeconds, execute: work)
    }

    func unload() { queue.async { self.idleUnload?.cancel(); self.transcriber = nil } }
}

/// English dictation read by Cohere Nano. Same shape as `EnglishSession`: the audio is kept while the key is held and read whole when
/// it is let go; with live words on, the newest ten seconds are read every second as a draft for the pill.
final class CohereSession: SttSession {
    private let handlers: SttHandlers
    private let engine = CohereEngine.shared
    private var closed = false           // main queue only
    private var transcriber: CohereTranscriber?   // engine queue only
    private var samples: [Float] = []    // engine queue only

    private let livePreview: Bool
    private var previewTimer: DispatchSourceTimer?   // engine queue only
    private var previewedUpTo = 0                    // engine queue only
    private var finishing = false                    // engine queue only
    private var finalReady = false                   // main queue only

    private static let previewWindow = sampleRate * 10
    private static let previewMinNew = sampleRate / 2
    private static let maxSamples = sampleRate * 60 * 20
    private static let minSamples = sampleRate * 3 / 10

    /// A long recording takes a while to read, and the first load of the day can be slow.
    var finishGrace: TimeInterval { 60 }

    init(handlers: SttHandlers, livePreview: Bool = false) {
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
                    self.handlers.onError((error as? LocalizedError)?.errorDescription ?? "The Cohere model could not start.")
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
            let audio = self.samples
            self.samples = []
            guard let transcriber = self.transcriber, audio.count >= Self.minSamples else {
                DispatchQueue.main.async { self.closeNow() }
                return
            }
            // A recording with no speech in it must not be read: the model would make up words.
            guard SpeechCheck.shared.hasSpeech(audio) else {
                DispatchQueue.main.async { self.closeNow() }
                return
            }
            var text = ""
            var failure: String?
            do {
                text = try transcriber.transcribe(audio)
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? "The Cohere model could not read that."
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
        engine.queue.async { [weak self] in self?.finishing = true; self?.stopPreview(); self?.samples = []; self?.transcriber = nil }
        DispatchQueue.main.async { self.closeNow() }
    }

    // MARK: Live words

    private func startPreview() {
        guard livePreview, previewTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: engine.queue)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in self?.previewTick() }
        previewTimer = timer
        timer.resume()
    }

    private func stopPreview() { previewTimer?.cancel(); previewTimer = nil }

    private func previewTick() {
        guard !finishing, let transcriber, samples.count >= sampleRate, samples.count - previewedUpTo >= Self.previewMinNew else { return }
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
