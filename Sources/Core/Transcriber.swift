import AVFoundation
import SwiftUI

@MainActor @Observable
final class Transcriber {
    enum Status { case idle, connecting, listening, finishing }
    enum StartResult { case ok, noKey, noMic }

    var status: Status = .idle
    var text = ""
    /// Words heard but still open to change (offline only), shown after the text in a lighter colour.
    var partial = ""
    var error: String?
    /// Smoothed voice level, 0 to 1. The glow and the bars follow it.
    var level = 0.0

    @ObservationIgnored private var session: SttSession?
    /// Set at the start of a recording when saving is switched on (Experimental), so the transcript is kept when it ends.
    @ObservationIgnored private var saving: (language: String, engine: String, from: Int)?
    /// The most recently saved transcript, so a screen can offer to open it.
    private(set) var lastSavedID: UUID?
    @ObservationIgnored private let capture: AudioSource
    /// Whether a finished recording is kept as a saved transcript when saving is switched on. Dictation and meetings keep
    /// their own records instead.
    @ObservationIgnored var savesTranscripts = true
    /// Dictation into other apps: Sarvam's Dictate service gives finished text, where the Transcribe screen wants plain transcription.
    @ObservationIgnored var forDictation = false

    init(source: AudioSource = AudioCapture()) { capture = source }
    /// The recent shape of the voice (pitch and loudness), which the glow's edge draws.
    @ObservationIgnored let trace = VoiceTrace()

    /// Audio captured while the socket (or the offline model) is still opening is held back, at 100 ms a chunk. Loading the
    /// offline model takes longer than opening a socket, so it is allowed a minute.
    private var maxBacklog = 100

    var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var isActive: Bool { status != .idle }

    func start(_ s: AppSettings) async -> StartResult {
        error = nil
        guard let provider = s.data.provider, s.isReady(provider) else {
            if s.data.provider == .offline {
                if let package = s.offlinePackage, case .downloading(let p) = OfflineModelStore.shared.state(package) {
                    error = "The offline model is still downloading (\(Int(p * 100))%). You can start as soon as it finishes."
                } else {
                    error = "The offline model for \(s.language.name) is not on this \(Platform.device) yet. Download it in Settings first."
                }
            } else {
                error = "Add your \(s.data.provider?.name ?? "service") key in Settings first."
            }
            return .noKey
        }
        guard await AVAudioApplication.requestRecordPermission() else { return .noMic }
        // The key may already have been let go and the dictation cancelled while the permission was checked; don't open the microphone then.
        guard !Task.isCancelled else { return .noKey }

        status = .connecting
        maxBacklog = provider == .offline ? 600 : 100
        // Start each recording session on a fresh line.
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        saving = s.experimental.saveTranscripts && savesTranscripts
            ? (s.data.language, provider == .offline ? s.offlineTier.rawValue : provider.rawValue, text.count) : nil

        // The microphone opens at once, in parallel with the socket, so the first words are not lost.
        // Until the service is ready the audio waits here, then goes up in order.
        var ready = false
        // The pill says "listening" only when both the model is ready and the microphone is really delivering sound, so nobody starts
        // speaking into a microphone that is still opening.
        var gotAudio = false
        var backlog: [Data] = []

        let handlers = SttHandlers(
            onStarted: { [weak self] in
                guard let self, let live = self.session else { return }
                ready = true
                for chunk in backlog { live.sendAudio(chunk) }
                backlog.removeAll()
                if gotAudio { self.status = .listening }
            },
            onDelta: { [weak self] in self?.text += $0 },
            onPartial: { [weak self] in self?.partial = $0 },
            onError: { [weak self] in self?.error = $0 },
            onClose: { [weak self] in self?.reset() }
        )
        let live = makeSession(
            provider: provider,
            options: SttOptions(apiKey: s.key(provider), language: s.language, speed: s.data.speed, style: s.style(for: provider), offlineTier: s.offlineTier, appleEnglish: s.usesAppleEnglish, sarvamDictate: forDictation, vocabulary: forDictation ? s.dictation.dictionary.map { ($0.heard, $0.write) } : [], forDictation: forDictation, englishLetters: forDictation && s.experimental.typesInEnglishLetters),
            handlers: handlers
        )
        session = live

        let handleChunk: (Data, Double) -> Void = { [weak self, weak live] chunk, loud in
            guard let self, let live else { return }
            if !gotAudio { gotAudio = true; if ready { self.status = .listening } }
            // Audio goes out before anything else, so nothing else can delay it.
            if ready { live.sendAudio(chunk) } else if backlog.count < self.maxBacklog { backlog.append(chunk) }
            // A gentle curve so quiet speech still moves the glow and loud speech does not simply pin it.
            self.level = min(1, pow(loud * 8, 0.6))
        }
        #if os(macOS)
        (capture as? AudioCapture)?.microphoneID = s.dictation.microphone
        #endif
        capture.onChunk = handleChunk
        trace.reset()
        capture.onVoice = { [weak self] level, hz in self?.trace.push(level: level, hz: hz, at: CACurrentMediaTime()) }
        #if DEBUG
        // `-wav <file>` plays a recorded 16 kHz mono clip into the session in place of the microphone, at real-time pace.
        if let path = Self.launchValue("-wav") {
            feedRecording(path, into: handleChunk, then: Self.launchValue("-then"))
            return .ok
        }
        #endif
        do {
            // Opening the microphone can take a few hundred milliseconds, and the key must not wait for it, so it is done off the
            // main thread; its audio comes back on the main queue as before.
            nonisolated(unsafe) let source = capture
            try await Task.detached(priority: .userInitiated) { try source.start() }.value
            Platform.keepAwake(true)
        } catch {
            self.error = "Could not start the microphone: \(error.localizedDescription)"
            live.close()
        }
        return .ok
    }

    /// Makes sure the microphone is closed (the system's orange dot goes out) whenever nothing is being recorded.
    func releaseMicrophone() {
        guard status == .idle else { return }
        capture.stop()
        Platform.keepAwake(false)
    }

    func stop() async {
        status = .finishing
        capture.stop()
        // Let the last buffered chunk reach the service before telling it we are done. Local models need only a brief handoff.
        let flushMs = (session?.finishGrace ?? 8) > 15 ? 25 : 120
        try? await Task.sleep(for: .milliseconds(flushMs))
        let current = session
        current?.finish()
        // The service closes the socket once it has finished; don't wait forever.
        let grace = current?.finishGrace ?? 8
        Task { try? await Task.sleep(for: .seconds(grace)); current?.close() }
    }

    /// Clears the screen. A recording still running keeps only what is said from now on.
    func clear() {
        text = ""
        if var s = saving { s.from = 0; saving = s }
    }

    #if DEBUG
    private static func launchValue(_ flag: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    private func feedRecording(_ path: String, into handle: @escaping (Data, Double) -> Void, then: String?) {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)), d.count > 44 else { return }
        var offset = 12
        var pcm = Data()
        while offset + 8 < d.count {
            let id = String(decoding: d[offset..<offset + 4], as: UTF8.self)
            let size = Int(d[offset + 4]) | Int(d[offset + 5]) << 8 | Int(d[offset + 6]) << 16 | Int(d[offset + 7]) << 24
            if id == "data" { pcm = d[(offset + 8)..<min(d.count, offset + 8 + size)]; break }
            offset += 8 + size
        }
        let bytesPerChunk = 3200
        Task { @MainActor in
            // Give the model a moment to load, then speak the clip, then a second of silence so the last phrase ends.
            var pos = 0
            while pos < pcm.count {
                let chunk = Data(pcm[(pcm.startIndex + pos)..<min(pcm.endIndex, pcm.startIndex + pos + bytesPerChunk)])
                handle(chunk, AudioCapture.loudness(chunk))
                pos += bytesPerChunk
                try? await Task.sleep(for: .milliseconds(100))
            }
            for _ in 0..<12 { handle(Data(count: bytesPerChunk), 0); try? await Task.sleep(for: .milliseconds(100)) }
            if then == "stop" { await stop() }
        }
    }
    #endif

    /// Keeps what was said in this recording, when saving is on. No audio is kept.
    private func saveFinishedRecording() {
        guard let info = saving else { return }
        saving = nil
        let said = String(text.dropFirst(min(info.from, text.count)))
        let lines = toLines(said)
        guard !lines.isEmpty else { return }
        let saved = SavedTranscript(language: info.language, engine: info.engine, segments: lines.map { TranscriptSegment(text: $0) })
        if (try? TranscriptStore.shared.save(saved)) != nil { lastSavedID = saved.id }
    }

    private func reset() {
        saveFinishedRecording()
        capture.stop()
        Platform.keepAwake(false)
        session = nil
        level = 0
        partial = ""
        status = .idle
    }
}
