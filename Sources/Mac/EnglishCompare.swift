import AVFoundation
import SwiftUI
import TranscribeCpp

/// Records one short English dictation and reads it with both English models, so the two can be judged on the person's own voice.
/// The recording stays in memory only and is dropped as soon as it has been read.
@MainActor @Observable
final class EnglishCompare {
    enum Phase: Equatable { case idle, recording, reading }
    struct Reading: Equatable { var text: String; var seconds: Double }

    private(set) var phase: Phase = .idle
    private(set) var parakeet: Reading?
    private(set) var apple: Reading?
    private(set) var note: String?
    private(set) var level = 0.0

    @ObservationIgnored private let capture = AudioCapture()
    @ObservationIgnored private var pcm = Data()

    /// Leaving the page while recording closes the microphone.
    func abort() { if phase == .recording { capture.stop(); level = 0; pcm = Data(); phase = .idle } }

    func toggle() { phase == .recording ? stop() : start() }

    private func start() {
        guard phase == .idle else { return }
        Task {
            guard await AVAudioApplication.requestRecordPermission() else { note = "Allow the microphone in System Settings."; return }
            if DictationController.shared.phase != .idle { note = "Finish dictating first."; return }
            pcm = Data(); parakeet = nil; apple = nil; note = nil
            capture.onChunk = { [weak self] chunk, loud in
                self?.pcm.append(chunk)
                self?.level = min(1, pow(loud * 8, 0.6))
            }
            capture.onVoice = nil
            do { try capture.start(); phase = .recording } catch { note = "Could not start the microphone." }
        }
    }

    private func stop() {
        capture.stop()
        level = 0
        // The microphone hands over its last chunk on the main queue; let it arrive before reading.
        phase = .reading
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            let audio: [Float] = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)).map { Float($0) / 32768 } }
            pcm = Data()
            guard audio.count >= 16_000 / 2 else { note = "That was too short. Speak for a few seconds."; phase = .idle; return }
            async let a = readApple(audio)
            async let p = readParakeet(audio)
            apple = await a
            parakeet = await p
            phase = .idle
        }
    }

    private func readApple(_ audio: [Float]) async -> Reading? {
        guard #available(macOS 26.0, *) else { return nil }
        let start = Date()
        do {
            guard let locale = await AppleSpeech.locale(for: "en") else { return nil }
            if !(await AppleSpeech.isInstalled(locale)) { try await AppleSpeech.install(locale) }
            let text = try await AppleSpeech.transcribe(audio, locale: locale)
            return Reading(text: text, seconds: Date().timeIntervalSince(start))
        } catch { return Reading(text: "(\(error.localizedDescription))", seconds: 0) }
    }

    private func readParakeet(_ audio: [Float]) async -> Reading? {
        guard let package = OfflineCatalog.shared.package(.english, language: "en"), OfflineModelStore.shared.isInstalled(package) else {
            return Reading(text: "(The Parakeet model is not on this Mac.)", seconds: 0)
        }
        let directory = OfflineModelStore.shared.directory(package)
        return await withCheckedContinuation { cont in
            EnglishEngine.shared.load(package: package, directory: directory) { result in
                let start = Date()
                switch result {
                case .success(let model):
                    let text = (try? model.session().run(audio).text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? ""
                    EnglishEngine.shared.scheduleUnload()
                    cont.resume(returning: Reading(text: text, seconds: Date().timeIntervalSince(start)))
                case .failure(let error):
                    cont.resume(returning: Reading(text: "(\(error.localizedDescription))", seconds: 0))
                }
            }
        }
    }
}

/// Settings, Dictation: record a few sentences and see what each English model wrote.
struct EnglishCompareCard: View {
    @State private var compare = EnglishCompare()

    var body: some View {
        card.onDisappear { compare.abort() }
    }

    private var card: some View {
        NvSection(title: "Compare on my voice", footer: "Speak a few sentences the way you dictate, then stop. Both models read it here and nothing is saved.") {
            NvRow(title: compare.phase == .recording ? "Recording…" : compare.phase == .reading ? "Reading it with both…" : "Record a test") {
                Button(compare.phase == .recording ? "Stop" : "Record") { compare.toggle() }
                    .buttonStyle(.glass(.secondary))
                    .disabled(compare.phase == .reading)
            }
            if let note = compare.note { NvDivider(); Text(note).font(.system(size: 12)).foregroundStyle(Color.nvMuted).padding(18) }
            if let r = compare.apple { NvDivider(); result("Apple", r) }
            if let r = compare.parakeet { NvDivider(); result("Parakeet", r) }
        }
    }

    private func result(_ name: String, _ r: EnglishCompare.Reading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).font(.system(size: 13, weight: .semibold))
                if r.seconds > 0 { Text(String(format: "%.1f s", r.seconds)).font(.system(size: 12)).foregroundStyle(Color.nvMuted) }
                Spacer()
                Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(r.text, forType: .string) }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.nvMuted)
            }
            Text(r.text.isEmpty ? "(nothing)" : r.text).font(.system(size: 14)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
    }
}
