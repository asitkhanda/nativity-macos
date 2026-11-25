import Foundation

/// Runs the Lite (Shruti) speech models through the Cactus engine.
///
/// The engine holds one model at a time, so every call goes through one queue. A model file is memory-mapped, not read into
/// memory: the system can drop its pages again when memory gets tight, which is why Lite is happy on small phones.
final class LiteEngine: @unchecked Sendable {
    static let shared = LiteEngine()

    let queue = DispatchQueue(label: "space.asit.nativity.lite", qos: .userInitiated)
    private var mapped: Data?          // the engine reads straight from this, so it stays alive while the model is in use
    private var loadedKey: String?

    /// Makes sure this package's model is the one loaded. Calls `done` on the engine queue.
    func load(package: OfflinePackage, directory: URL, done: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            if self.loadedKey == package.id { done(.success(())); return }
            let url = directory.appendingPathComponent("shruti.cact")
            guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else {
                done(.failure(OfflineError.missingFile("shruti.cact"))); return
            }
            let result = data.withUnsafeBytes { raw in
                cactus_load(raw.bindMemory(to: UInt8.self).baseAddress, UInt64(raw.count))
            }
            guard result == 0 else {
                let reason = cactus_last_error().map { String(cString: $0) } ?? "code \(result)"
                self.loadedKey = nil
                done(.failure(OfflineError.badOutput(reason))); return
            }
            self.mapped = data
            self.loadedKey = package.id
            // A new model starts with a clean stream.
            var scratch = [CChar](repeating: 0, count: 4096)
            _ = cactus_stream_transcribe_stop(&scratch, Int32(scratch.count))
            done(.success(()))
        }
    }

    /// Loads the model ahead of time, so the first tap on the mic does not wait for it.
    func preload(package: OfflinePackage, directory: URL) {
        load(package: package, directory: directory) { _ in }
    }

    /// Reads a whole recording at once. Runs on the engine queue, with the model loaded.
    func transcribeWhole(_ samples: [Float], language: String) -> String {
        var out = [CChar](repeating: 0, count: 65536)
        _ = samples.withUnsafeBufferPointer { p in
            cactus_transcribe(p.baseAddress, Int32(samples.count), language, nil, 0, &out, Int32(out.count))
        }
        let json = String(cString: out)
        guard let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return json }
        return ((object["text"] as? String) ?? (object["response"] as? String) ?? json).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Offline transcription with a Lite model, shown while the person is still talking.
///
/// The engine takes about a second of audio at a time. Each reading gives back the words it is sure of and a few it is not:
/// the sure words are added to the text for good, and the others are shown lighter until the next reading settles them.
final class LiteSession: SttSession {
    private let handlers: SttHandlers
    private let language: String
    private let engine = LiteEngine.shared
    private var closed = false          // touched on the engine queue and on main only through `closeNow`
    private var buffer: [Float] = []    // engine queue only
    private var spoke = false           // engine queue only
    private var lastPending = ""        // engine queue only

    private static let chunk = 16000    // one second at 16 kHz
    private static let outputSize = 32768

    var finishGrace: TimeInterval { 15 }

    init(package: OfflinePackage, language: String, directory: URL, handlers: SttHandlers) {
        self.handlers = handlers
        self.language = language
        engine.load(package: package, directory: directory) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                switch result {
                case .success: self.handlers.onStarted()
                case .failure(let error):
                    self.handlers.onError((error as? LocalizedError)?.errorDescription ?? "The offline model could not start.")
                    self.closeNow()
                }
            }
        }
    }

    // MARK: Audio in

    func sendAudio(_ pcm: Data) {
        let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        guard !floats.isEmpty else { return }
        engine.queue.async { [weak self] in
            guard let self, !self.closed else { return }
            self.buffer.append(contentsOf: floats)
            while self.buffer.count >= Self.chunk {
                let piece = Array(self.buffer.prefix(Self.chunk))
                self.buffer.removeFirst(Self.chunk)
                self.read(piece)
            }
        }
    }

    func finish() {
        engine.queue.async { [weak self] in
            guard let self, !self.closed else { return }
            if !self.buffer.isEmpty { let rest = self.buffer; self.buffer = []; self.read(rest) }
            var out = [CChar](repeating: 0, count: Self.outputSize)
            _ = cactus_stream_transcribe_stop(&out, Int32(out.count))
            var text = Self.field("text", in: out)
            // Whatever the engine was still unsure of is kept rather than dropped.
            if text.isEmpty { text = self.lastPending }
            self.lastPending = ""
            DispatchQueue.main.async {
                guard !self.closed else { return }
                if !text.isEmpty { self.handlers.onDelta(text + "\n") } else if self.spoke { self.handlers.onDelta("\n") }
                self.handlers.onPartial("")
                self.closeNow()
            }
        }
    }

    func close() { closeNow() }

    // MARK: Reading

    /// Hands one stretch of audio to the engine and passes on what comes back. Runs on the engine queue.
    private func read(_ samples: [Float]) {
        var out = [CChar](repeating: 0, count: Self.outputSize)
        let language = self.language
        _ = samples.withUnsafeBufferPointer { p in
            cactus_stream_transcribe_process(p.baseAddress, Int32(samples.count), language, nil, &out, Int32(out.count))
        }
        let text = Self.field("text", in: out)
        let pending = Self.field("pending", in: out)
        lastPending = pending
        if !text.isEmpty { spoke = true }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            if !text.isEmpty { self.handlers.onDelta(text + " ") }
            self.handlers.onPartial(pending)
        }
    }

    private static func field(_ name: String, in out: [CChar]) -> String {
        let json = String(cString: out)
        guard let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              let value = object[name] as? String else { return "" }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func closeNow() {
        guard !closed else { return }
        closed = true
        handlers.onClose()
    }
}
