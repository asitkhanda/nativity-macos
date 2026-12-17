import Foundation

let sampleRate = 16000

struct SttOptions {
    let apiKey: String
    let language: Lang
    let speed: Speed
    let style: Style
    /// Offline only: which model was chosen.
    var offlineTier: OfflineTier = .lite
    /// English only: read it with Apple's on-device speech model.
    var appleEnglish = false
    /// English only: read it with Cohere Nano (Core ML).
    var cohereEnglish = false
    /// English only: read it with Parakeet (Core ML).
    var parakeetEnglish = false
    /// Online Sarvam only: use Sarvam Dictate (finished text with punctuation, fillers removed, names spelled as in the dictionary)
    /// instead of plain transcription. Set for dictation into other apps.
    var sarvamDictate = false
    /// What was heard, and what to write instead, sent to Sarvam Dictate as its custom vocabulary.
    var vocabulary: [(heard: String, write: String)] = []
    /// Dictation into another app: the text is typed once, when the key is let go. Nothing is shown while the person speaks, unless `livePreview` is on.
    var forDictation = false
    /// Dictation in an Indian language, typed in English letters.
    var englishLetters = false
    /// Dictation only, English only: while the person speaks, the audio so far is read every second as a quick draft and sent as `onPartial`,
    /// for the pill to show. The text that is typed still comes from the one full read when the key is let go, so the draft cannot change it.
    var livePreview = false
}

/// Callbacks always arrive on the main queue.
struct SttHandlers {
    var onStarted: () -> Void
    /// New text to append to the transcript.
    var onDelta: (String) -> Void
    /// Words that are heard but may still change, shown in a lighter colour after the text. Only the offline service uses it.
    var onPartial: (String) -> Void = { _ in }
    /// Text that is final and will be the start of what `onDelta` gives at the end (the offline model reads a long recording in pieces as
    /// it is spoken). It is the whole of it so far, not a new piece. Lets the clean-up begin before the key is let go.
    var onCommitted: (String) -> Void = { _ in }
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

/// A session for when no model is there to listen: it reports why and closes, so the person is told instead of left talking to nothing.
final class UnavailableSession: SttSession {
    private let handlers: SttHandlers
    private let message: String
    private var done = false
    init(handlers: SttHandlers, message: String) {
        self.handlers = handlers
        self.message = message
        DispatchQueue.main.async { [weak self] in self?.fail() }
    }
    private func fail() {
        guard !done else { return }
        done = true
        handlers.onError(message)
        handlers.onClose()
    }
    func sendAudio(_ pcm: Data) {}
    func finish() {}
    func close() { done = true }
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

// MARK: - Sarvam Dictate
// https://docs.sarvam.ai/api-reference/dictate/ws
// Audio goes up as JSON frames with base64 PCM. Each pause or end of turn brings back one `dictation.final` with the finished text:
// fillers removed, punctuation and numbers written out, and the custom vocabulary spelled as given.
final class SarvamDictateSession: SocketSession, SttSession {
    private var finishing = false
    private var finishTimer: Timer?
    private let vocabulary: [[String: Any]]

    init(options: SttOptions, handlers: SttHandlers) {
        var c = URLComponents(string: "wss://api.sarvam.ai/v2/dictate/ws")!
        // Dictate's code for Odia is or-IN; the older endpoint's is od-IN.
        let code = (options.language.sarvam ?? "auto").replacingOccurrences(of: "od-IN", with: "or-IN")
        c.queryItems = [
            .init(name: "language_code", value: code),
            .init(name: "mode", value: options.style == .native ? "transcribe" : "codemix"),
            .init(name: "sample_rate", value: String(sampleRate)),
            .init(name: "encoding", value: "linear16"),
        ]
        // A word list in the form Sarvam asks for: the right spelling, and how it sounds. One sound belongs to one word only.
        var seen = Set<String>()
        vocabulary = options.vocabulary.compactMap { entry in
            let word = entry.write.trimmingCharacters(in: .whitespaces), heard = entry.heard.trimmingCharacters(in: .whitespaces)
            guard (1...64).contains(word.count), (1...64).contains(heard.count), seen.insert(heard.lowercased()).inserted else { return nil }
            return ["word": word, "sounds_like": [heard]]
        }
        super.init(url: c.url!, headers: ["Api-Subscription-Key": options.apiKey], handlers: handlers)
    }

    override func handle(text: String) {
        guard let msg = json(text) else { return }
        switch msg["event"] as? String {
        case "session.begin":
            if !vocabulary.isEmpty, let d = try? JSONSerialization.data(withJSONObject: ["event": "config.update", "vocabulary": Array(vocabulary.prefix(1000))]),
               let s = String(data: d, encoding: .utf8) { task.send(.string(s)) { _ in } }
            markReady()
            handlers.onStarted()
        case "dictation.final":
            if let t = (msg["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { handlers.onDelta(t + "\n") }
        case "session.end":
            close()
        case "error":
            let fatal = (msg["is_fatal"] as? Bool) ?? false
            if fatal { handlers.onError((msg["message"] as? String) ?? (msg["code"] as? String) ?? "Unknown error from Sarvam") }
        default: break
        }
    }

    func sendAudio(_ pcm: Data) {
        guard isReady else { return }
        let body: [String: Any] = ["event": "audio_input", "audio": pcm.base64EncodedString()]
        if let d = try? JSONSerialization.data(withJSONObject: body), let s = String(data: d, encoding: .utf8) { task.send(.string(s)) { _ in } }
    }

    func finish() {
        guard isReady else { return }
        finishing = true
        task.send(.string(#"{"event":"end"}"#)) { _ in }
        // The finished text for the last turn can take a moment; `session.end` closes it, and this is the fallback.
        finishTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in self?.close() }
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

// MARK: - ElevenLabs
// https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
final class ElevenLabsSession: SocketSession, SttSession {
    private var finishing = false
    private var finishTimer: Timer?

    init(options: SttOptions, handlers: SttHandlers) {
        var c = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
        c.queryItems = [
            .init(name: "model_id", value: "scribe_v2_realtime"),
            .init(name: "audio_format", value: "pcm_\(sampleRate)"),
            .init(name: "language_code", value: options.language.elevenlabs ?? "en"),
        ]
        super.init(url: c.url!, headers: ["xi-api-key": options.apiKey], handlers: handlers)
    }

    override func handle(text: String) {
        guard let msg = json(text) else { return }
        switch msg["message_type"] as? String {
        case "session_started":
            markReady()
            handlers.onStarted()
        case "committed_transcript":
            if let t = msg["text"] as? String, !t.isEmpty {
                handlers.onDelta(t.trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
            }
            if finishing { armFinish(after: 0.7) }
        case "error", "input_error":
            handlers.onError((msg["error"] as? String) ?? (msg["message"] as? String) ?? "Unknown error from ElevenLabs")
        default: break
        }
    }

    func sendAudio(_ pcm: Data) {
        guard isReady else { return }
        let body: [String: Any] = [
            "message_type": "input_audio_chunk",
            "audio_base_64": pcm.base64EncodedString(),
            "sample_rate": sampleRate,
            "commit": false,
        ]
        if let d = try? JSONSerialization.data(withJSONObject: body), let s = String(data: d, encoding: .utf8) {
            task.send(.string(s)) { _ in }
        }
    }

    func finish() {
        guard isReady else { return }
        finishing = true
        let body: [String: Any] = [
            "message_type": "input_audio_chunk",
            "audio_base_64": "",
            "sample_rate": sampleRate,
            "commit": true,
        ]
        if let d = try? JSONSerialization.data(withJSONObject: body), let s = String(data: d, encoding: .utf8) {
            task.send(.string(s)) { _ in }
        }
        armFinish(after: 4)
    }

    private func armFinish(after s: TimeInterval) {
        finishTimer?.invalidate()
        finishTimer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in self?.close() }
    }
}

func makeSession(provider: Provider, options: SttOptions, handlers: SttHandlers) -> SttSession {
    switch provider {
    case .sarvam: return options.sarvamDictate ? SarvamDictateSession(options: options, handlers: handlers) : SarvamSession(options: options, handlers: handlers)
    case .chariot: return ChariotSession(options: options, handlers: handlers)
    case .elevenlabs: return ElevenLabsSession(options: options, handlers: handlers)
    case .offline:
        let catalog = OfflineCatalog.shared
        let language = options.language.id
        if language == "en", options.cohereEnglish, CoreMLEnglishEngine.cohere.isInstalled { return CoreMLEnglishSession(engine: .cohere, handlers: handlers, livePreview: options.livePreview) }
        if language == "en", options.parakeetEnglish, CoreMLEnglishEngine.parakeet.isInstalled { return CoreMLEnglishSession(engine: .parakeet, handlers: handlers, livePreview: options.livePreview) }
        if language == "en", options.appleEnglish, #available(macOS 26.0, iOS 26.0, *) { return AppleEnglishSession(handlers: handlers, livePreview: options.livePreview) }
        // English letters in a language our rules do not cover (Nepali, Urdu, Kashmiri, Maithili): Apple's model writes it that way itself.
        if options.forDictation, options.englishLetters, language != "en", !IndicRoman.supports(language), #available(macOS 26.0, iOS 26.0, *),
           AppleSpeech.languages.contains(language) {
            return AppleEnglishSession(language: language, handlers: handlers)
        }
        // English is read by one of the three models above. If none of them is on this Mac, say so instead of listening.
        if language == "en" { return UnavailableSession(handlers: handlers, message: "No English speech model is on this Mac yet. Nativity is downloading one; until then, choose Apple's model in Settings if your Mac has it.") }
        // The caller has already checked the model is installed; this only finds where it lives.
        let package = catalog.package(options.offlineTier, language: language) ?? catalog.package(.accurate, language: language)!
        let directory = OfflineModelStore.directory(package.id)
        // Dictation types its text once, at the end, so the recording is read whole instead of streamed: far fewer lost words.
        if options.forDictation {
            let reader: OfflineDictationSession.Reader = package.tier == .lite
                ? .lite(package: package, language: language, directory: directory)
                : .offline(package: package, language: language, directory: directory)
            return OfflineDictationSession(reader: reader, handlers: handlers)
        }
        if package.tier == .lite { return LiteSession(package: package, language: language, directory: directory, handlers: handlers) }
        return OfflineSession(package: package, language: language, directory: directory, handlers: handlers)
    }
}
