import AVFoundation
import Foundation
import Speech

/// English dictation with Apple's own on-device speech model (SpeechAnalyzer, macOS 26 and later). It runs entirely on the Mac, needs no
/// download of ours (the system fetches its language asset once) and is the alternative to Parakeet.
@available(macOS 26.0, iOS 26.0, *)
enum AppleSpeech {
    enum Failure: LocalizedError {
        case unsupported, noFormat
        var errorDescription: String? {
            switch self {
            case .unsupported: "Apple's speech model does not support this language on this Mac."
            case .noFormat: "Apple's speech model could not take this audio."
            }
        }
    }

    /// The locale to ask for: English as the person's Mac is set up for it (en-IN, en-GB, ...) when Apple has it, else US English.
    static func locale(for language: String) async -> Locale? {
        let supported = await SpeechTranscriber.supportedLocales
        let preferred = Locale.current
        if language == "en" {
            if preferred.language.languageCode?.identifier == "en", let m = supported.first(where: { $0.identifier(.bcp47) == preferred.identifier(.bcp47) }) { return m }
            return supported.first { $0.identifier(.bcp47) == "en-US" }
        }
        return supported.first { $0.language.languageCode?.identifier == language }
    }

    static func isInstalled(_ locale: Locale) async -> Bool {
        await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
    }

    /// Fetches Apple's language asset if it is not on the Mac yet.
    static func install(_ locale: Locale) async throws {
        let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await request.downloadAndInstall() }
    }

    /// Reads a whole recording (16 kHz mono floats) and returns its text.
    static func transcribe(_ samples: [Float], locale: Locale) async throws -> String {
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Failure.noFormat }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collector = Task { () -> String in
            var text = ""
            for try await result in transcriber.results { text += String(result.text.characters) }
            return text
        }
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await analyzer.start(inputSequence: stream)
        // Apple's model gets half a second of silence after the speech, so the last word is closed off the way a pause would.
        let padded = samples + [Float](repeating: 0, count: 8000)
        if let buffer = convert(padded, to: format) { input.yield(AnalyzerInput(buffer: buffer)) }
        input.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await collector.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func convert(_ samples: [Float], to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let source = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let inBuffer = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        inBuffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { inBuffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        if format.sampleRate == 16000, format.commonFormat == .pcmFormatFloat32, format.channelCount == 1 { return inBuffer }
        guard let converter = AVAudioConverter(from: source, to: format) else { return nil }
        let capacity = AVAudioFrameCount(Double(samples.count) * format.sampleRate / 16000) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true; status.pointee = .haveData; return inBuffer
        }
        return error == nil ? out : nil
    }
}

/// A dictation session that keeps the audio while the key is held and reads it with Apple's model when it is let go.
@available(macOS 26.0, iOS 26.0, *)
final class AppleEnglishSession: SttSession {
    private let handlers: SttHandlers
    private let lock = NSLock()
    private var samples: [Float] = []
    private var closed = false
    private var locale: Locale?
    private static let maxSamples = sampleRate * 60 * 20

    var finishGrace: TimeInterval { 60 }

    init(handlers: SttHandlers) {
        self.handlers = handlers
        Task { [weak self] in
            guard let found = await AppleSpeech.locale(for: "en") else { self?.fail(AppleSpeech.Failure.unsupported); return }
            do {
                if !(await AppleSpeech.isInstalled(found)) { try await AppleSpeech.install(found) }
            } catch { self?.fail(error); return }
            await MainActor.run {
                guard let self, !self.closed else { return }
                self.locale = found
                self.handlers.onStarted()
            }
        }
    }

    private func fail(_ error: Error) {
        Task { @MainActor [weak self] in
            guard let self, !self.closed else { return }
            self.handlers.onError((error as? LocalizedError)?.errorDescription ?? "Apple's speech model could not start.")
            self.closeNow()
        }
    }

    func sendAudio(_ pcm: Data) {
        let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        lock.lock(); defer { lock.unlock() }
        let room = Self.maxSamples - samples.count
        if room > 0 { samples.append(contentsOf: floats.prefix(room)) }
    }

    func finish() {
        lock.lock(); let audio = samples; samples = []; lock.unlock()
        guard let locale, audio.count >= sampleRate * 3 / 10, SpeechCheck.shared.hasSpeech(audio) else { Task { @MainActor in self.closeNow() }; return }
        Task { [weak self] in
            var text = "", failure: Error?
            do { text = try await AppleSpeech.transcribe(audio, locale: locale) } catch { failure = error }
            await MainActor.run {
                guard let self, !self.closed else { return }
                if let failure { self.handlers.onError((failure as? LocalizedError)?.errorDescription ?? "Apple's speech model could not read that.") }
                else if !text.isEmpty { self.handlers.onDelta(text + "\n") }
                self.closeNow()
            }
        }
    }

    func close() {
        lock.lock(); samples = []; lock.unlock()
        Task { @MainActor in self.closeNow() }
    }

    @MainActor private func closeNow() {
        guard !closed else { return }
        closed = true
        handlers.onClose()
    }
}
