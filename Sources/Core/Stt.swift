import Foundation

let sampleRate = 16000

struct SttOptions {
    let apiKey: String
    let language: Lang
    let speed: Speed
    let style: Style
    /// Offline only: which model was chosen.
    var offlineTier: OfflineTier = .lite
}

/// Callbacks always arrive on the main queue.
struct SttHandlers {
    var onStarted: () -> Void
    /// New text to append to the transcript.
    var onDelta: (String) -> Void
    /// Words that are heard but may still change, shown in a lighter colour after the text. Only the offline service uses it.
    var onPartial: (String) -> Void = { _ in }
    var onError: (String) -> Void
    var onClose: () -> Void
}

protocol SttSession: AnyObject {
    /// One chunk of 16-bit little-endian mono PCM at 16 kHz.
    func sendAudio(_ pcm: Data)
    /// Tell the service no more audio is coming. It finishes any partial text, then closes.
    func finish()
    func close()
    /// How long to wait for the service to finish after `finish()` before giving up and closing.
    var finishGrace: TimeInterval { get }
}

extension SttSession {
    var finishGrace: TimeInterval { 8 }
}

/// Shared WebSocket plumbing for both services.
class SocketSession: NSObject, URLSessionWebSocketDelegate {
    let handlers: SttHandlers
    private var session: URLSession!
    fileprivate var task: URLSessionWebSocketTask!
    private(set) var isOpen = false
    private(set) var closed = false

    init(url: URL, headers: [String: String], handlers: SttHandlers) {
        self.handlers = handlers
        super.init()
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        task = session.webSocketTask(with: req)
        task.resume()
        receive()
    }

    var isReady: Bool { isOpen && !closed }

    func didOpen() {}
    func handle(text: String) {}

    private func receive() {
        task.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                if case .success(let message) = result {
                    if case .string(let s) = message { self.handle(text: s) }
                    self.receive()
                }
            }
        }
    }

    func close() {
        if !closed { task.cancel(with: .normalClosure, reason: nil) }
    }

    func markReady() { isOpen = true }

    func urlSession(_ s: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol p: String?) {
        didOpen()
    }

    func urlSession(_ s: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith code: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        finishClose()
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil, !closed { handlers.onError("Connection problem. Check your internet and API key.") }
        finishClose()
    }

    private func finishClose() {
        guard !closed else { return }
        closed = true
        isOpen = false
        session.invalidateAndCancel()
        handlers.onClose()
    }

    fileprivate func json(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }
}

// MARK: - Sarvam
// https://docs.sarvam.ai/api-reference/speech-to-text/transcribe/ws
// Audio goes up as JSON frames holding base64 PCM. Results come back as whole segments.
final class SarvamSession: SocketSession, SttSession {
    private var finishing = false
    private var finishTimer: Timer?

    init(options: SttOptions, handlers: SttHandlers) {
        var c = URLComponents(string: "wss://api.sarvam.ai/speech-to-text/ws")!
        c.queryItems = [
            .init(name: "model", value: "saaras:v4"),
            .init(name: "language-code", value: options.language.sarvam ?? "hi-IN"),
            // "In native script" transcribes everything in the language's script; "In English letters" keeps English words in English.
            .init(name: "mode", value: options.style == .native ? "transcribe" : "codemix"),
            .init(name: "sample_rate", value: String(sampleRate)),
            .init(name: "input_audio_codec", value: "pcm_s16le"),
            .init(name: "flush_signal", value: "true"),
        ]
        super.init(url: c.url!, headers: ["Api-Subscription-Key": options.apiKey], handlers: handlers)
    }

    override func didOpen() {
        markReady()
        handlers.onStarted()
    }

    override func handle(text: String) {
        guard let msg = json(text) else { return }
        let type = msg["type"] as? String
        let data = msg["data"] as? [String: Any]
        if type == "data", let t = data?["transcript"] as? String, !t.isEmpty {
            // Each result is a finished segment, so it becomes its own line.
            handlers.onDelta(t.trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
            // After a flush, the answer is the last thing we wait for; close shortly after it arrives.
            if finishing { armFinish(after: 0.7) }
        } else if type == "error" {
            handlers.onError((data?["error"] as? String) ?? (data?["code"] as? String) ?? "Unknown error from Sarvam")
        }
    }

    func sendAudio(_ pcm: Data) {
        guard isReady else { return }
        let body: [String: Any] = ["audio": ["data": pcm.base64EncodedString(), "sample_rate": String(sampleRate), "encoding": "audio/wav"]]
        if let d = try? JSONSerialization.data(withJSONObject: body), let s = String(data: d, encoding: .utf8) {
            task.send(.string(s)) { _ in }
        }
    }

    func finish() {
        guard isReady else { return }
        finishing = true
        task.send(.string(#"{"type":"flush"}"#)) { _ in }
        // Segments can take a while to come back, so wait for them rather than cutting the tail off.
        armFinish(after: 6)
    }

    private func armFinish(after s: TimeInterval) {
        finishTimer?.invalidate()
        finishTimer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in self?.close() }
    }
}

// MARK: - Chariot
// https://docs.chariot.in/guides/speech-to-text/quickstart
final class ChariotSession: SocketSession, SttSession {
    init(options: SttOptions, handlers: SttHandlers) {
        var c = URLComponents(string: "wss://api.chariot.in/v1/asr/ws")!
        c.queryItems = [
            .init(name: "audio_format", value: "pcm_\(sampleRate)"),
            .init(name: "language", value: options.language.chariot ?? "none"),
            .init(name: "mode", value: options.speed.rawValue),
            .init(name: "style", value: options.style == .native ? "native" : "codemix"),
        ]
        super.init(url: c.url!, headers: ["chariotai-api-key": options.apiKey], handlers: handlers)
    }

    override func handle(text: String) {
        guard let msg = json(text) else { return }
        switch msg["type"] as? String {
        case "session.started":
            markReady()
            handlers.onStarted()
        case "transcript.delta":
            if let t = msg["text"] as? String, !t.isEmpty { handlers.onDelta(t) }
        case "error":
            handlers.onError((msg["message"] as? String) ?? (msg["code"] as? String) ?? "Unknown error from Chariot")
        default: break
        }
    }

    func sendAudio(_ pcm: Data) {
        if isReady { task.send(.data(pcm)) { _ in } }
    }

    func finish() {
        if isReady { task.send(.string(#"{"type":"input.done"}"#)) { _ in } }
    }
}

func makeSession(provider: Provider, options: SttOptions, handlers: SttHandlers) -> SttSession {
    switch provider {
    case .sarvam: return SarvamSession(options: options, handlers: handlers)
    case .chariot: return ChariotSession(options: options, handlers: handlers)
    case .offline:
        let catalog = OfflineCatalog.shared
        let language = options.language.id
        // The caller has already checked the model is installed; this only finds where it lives.
        let package = catalog.package(options.offlineTier, language: language) ?? catalog.package(.accurate, language: language)!
        let directory = OfflineModelStore.directory(package.id)
        if package.tier == .lite { return LiteSession(package: package, language: language, directory: directory, handlers: handlers) }
        return OfflineSession(package: package, language: language, directory: directory, handlers: handlers)
    }
}
