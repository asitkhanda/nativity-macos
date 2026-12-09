import Foundation
import TranscribeCpp

/// Keeps the English dictation model loaded between dictations, and loads it off the main thread.
///
/// The model is NVIDIA's Parakeet TDT 0.6B v2 (CC BY 4.0), in the GGUF form published by the Handy project and run by its open
/// transcribe.cpp engine (MIT) on the Mac's GPU. The weights are memory-mapped, so the system can take their pages back when memory
/// is short. The model is also let go after a while without use, and when the system asks for memory back.
final class EnglishEngine: @unchecked Sendable {
    static let shared = EnglishEngine()

    /// All model work happens on this one queue, so dictations are read in order and the model is never used from two places at once.
    let queue = DispatchQueue(label: "space.asit.nativity.english", qos: .userInitiated)
    private var model: Model?
    private var loadedPath: String?
    private var idleUnload: DispatchWorkItem?
    private var pressure: DispatchSourceMemoryPressure?

    /// How long the model is kept after the last dictation.
    private static let idleSeconds: Double = 600

    private init() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in self?.unload() }
        source.resume()
        pressure = source
    }

    /// Loads (or reuses) the model in a package's folder. Calls `done` on the engine queue.
    func load(package: OfflinePackage, directory: URL, done: @escaping (Result<Model, Error>) -> Void) {
        queue.async {
            self.idleUnload?.cancel()
            guard let name = package.files.first?.name else { done(.failure(OfflineError.missingFile("the English model"))); return }
            let path = directory.appendingPathComponent(name).path
            if let model = self.model, self.loadedPath == path { done(.success(model)); return }
            self.model = nil; self.loadedPath = nil
            guard FileManager.default.fileExists(atPath: path) else { done(.failure(OfflineError.missingFile(name))); return }
            do {
                let loaded = try Model(path: path)
                self.model = loaded; self.loadedPath = path
                done(.success(loaded))
            } catch {
                done(.failure(error))
            }
        }
    }

    /// Loads the model ahead of time, so the first dictation does not wait for it.
    func preload(package: OfflinePackage, directory: URL) {
        load(package: package, directory: directory) { _ in self.scheduleUnload() }
    }

    /// Starts the idle countdown. Runs on the engine queue.
    func scheduleUnload() {
        idleUnload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.model = nil; self?.loadedPath = nil }
        idleUnload = work
        queue.asyncAfter(deadline: .now() + Self.idleSeconds, execute: work)
    }

    func unload() {
        queue.async { self.idleUnload?.cancel(); self.model = nil; self.loadedPath = nil }
    }
}

/// Offline English dictation. The audio is kept while the key is held; when it is let go the whole recording is read in one go, which
/// is what this model is built for and gives its best accuracy. It is fast: a minute of speech takes a few seconds on Apple silicon.
final class EnglishSession: SttSession {
    private let handlers: SttHandlers
    private let engine = EnglishEngine.shared
    private var closed = false           // changed only on the main queue
    private var model: Model?            // engine queue only
    private var preallocatedSession: TranscribeCpp.Session? // engine queue only
    private var samples: [Float] = []    // engine queue only
    private var dropped = false          // engine queue only

    // The live words in the pill (see `SttOptions.livePreview`). They are only a draft: the text that is typed is the one full read in `finish`.
    private let livePreview: Bool
    private var previewTimer: DispatchSourceTimer?      // engine queue only
    private var previewSession: TranscribeCpp.Session?  // engine queue only; kept apart from the one the full read uses
    private var previewedUpTo = 0                       // engine queue only: how many samples the last draft covered
    private var finishing = false                       // engine queue only
    private var finalReady = false                      // main queue only: once the full read is in, late drafts are dropped
    /// A draft reads the last ten seconds only, so it stays quick however long the person talks; the pill shows just the newest words.
    private static let previewWindow = sampleRate * 10
    private static let previewMinNew = sampleRate / 2

    /// Reading a long recording takes a while, so the person is given longer than for the other models.
    var finishGrace: TimeInterval { 60 }

    /// About twenty minutes of speech. Past that the rest is not kept, so a recording left running cannot fill the memory.
    private static let maxSamples = sampleRate * 60 * 20
    /// A recording shorter than this is a stray tap, not speech.
    private static let minSamples = sampleRate * 3 / 10

    init(package: OfflinePackage, directory: URL, handlers: SttHandlers, livePreview: Bool = false) {
        self.handlers = handlers
        self.livePreview = livePreview
        engine.load(package: package, directory: directory) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let model):
                self.model = model
                self.preallocatedSession = try? model.session()
                self.startPreview()
                DispatchQueue.main.async { if !self.closed { self.handlers.onStarted() } }
            case .failure(let error):
                DispatchQueue.main.async {
                    guard !self.closed else { return }
                    self.handlers.onError((error as? LocalizedError)?.errorDescription ?? "The English model could not start.")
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
            if room <= 0 { self.dropped = true; return }
            self.samples.append(contentsOf: floats.prefix(room))
            if floats.count > room { self.dropped = true }
        }
    }

    func finish() {
        engine.queue.async { [weak self] in
            guard let self else { return }
            self.finishing = true
            self.stopPreview()
            let audio = self.samples
            self.samples = []
            guard let model = self.model, audio.count >= Self.minSamples else {
                DispatchQueue.main.async { self.closeNow() }
                return
            }
            var text = ""
            var failure: String?
            // A recording with no speech in it (a held key and a quiet room) must not be read: the model would make up words.
            guard SpeechCheck.shared.hasSpeech(audio) else {
                DispatchQueue.main.async { self.closeNow() }
                return
            }
            do {
                let session = try self.preallocatedSession ?? model.session()
                self.preallocatedSession = nil
                text = try session.run(audio).text.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? "The English model could not read that."
            }
            self.preallocatedSession = nil
            self.model = nil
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
        engine.queue.async { [weak self] in self?.finishing = true; self?.stopPreview(); self?.samples = []; self?.preallocatedSession = nil; self?.model = nil }
        DispatchQueue.main.async { self.closeNow() }
    }

    // MARK: Live words

    /// Every second, reads the newest stretch of audio and sends it as the pill's draft. Engine queue only.
    private func startPreview() {
        guard livePreview, previewTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: engine.queue)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in self?.previewTick() }
        previewTimer = timer
        timer.resume()
    }

    private func stopPreview() {
        previewTimer?.cancel(); previewTimer = nil
        previewSession = nil
    }

    private func previewTick() {
        // Not while the full read is waiting or running, and not until there is something new to read.
        guard !finishing, let model, samples.count >= sampleRate, samples.count - previewedUpTo >= Self.previewMinNew else { return }
        previewedUpTo = samples.count
        let window = Array(samples.suffix(Self.previewWindow))
        guard SpeechCheck.shared.hasSpeech(window) else { return }
        do {
            let session = try previewSession ?? model.session()
            previewSession = session
            let text = try session.run(window).text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.closed, !self.finalReady else { return }
                self.handlers.onPartial(text)
            }
        } catch {
            previewSession = nil   // a draft that fails is skipped; the full read is unaffected
        }
    }

    private func closeNow() {
        guard !closed else { return }
        closed = true
        handlers.onPartial("")
        handlers.onClose()
    }
}
