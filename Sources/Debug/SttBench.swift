#if DEBUG
import AppKit
import Foundation

/// `-sttbench <folder>` reads every `name.wav` (16 kHz mono) in a folder through the offline models, the way dictation would, and
/// writes one JSON line per reading to `<folder>/results.jsonl`, then quits. Nothing is typed anywhere.
///
/// `-tiers quick,accurate` limits the models; `-modes dictate,stream,whole` limits how each clip is read:
/// - `dictate`: the session dictation really uses, fed at real-time pace, finished as when the key is let go;
/// - `stream`: the live streaming session, fed at real-time pace (what dictation used before);
/// - `whole`: the model reading the whole clip at once, as a reference.
@MainActor
enum SttBench {
    static let isRunning = CommandLine.arguments.contains("-sttbench")

    static func runIfAsked() {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "-sttbench"), i + 1 < a.count else { return }
        let folder = URL(fileURLWithPath: a[i + 1])
        let tiers = value("-tiers", in: a)?.split(separator: ",").compactMap { OfflineTier(rawValue: String($0)) } ?? [.lite, .quick, .accurate, .vaani]
        let modes = value("-modes", in: a)?.split(separator: ",").map(String.init) ?? ["dictate", "stream", "whole"]
        Task { @MainActor in
            // No window and no Dock icon: this copy only reads files.
            NSApp.setActivationPolicy(.prohibited)
            for w in NSApp.windows { w.orderOut(nil) }
            await run(folder: folder, tiers: tiers, modes: modes)
            exit(0)
        }
    }

    private static func value(_ flag: String, in a: [String]) -> String? {
        guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    private static func run(folder: URL, tiers: [OfflineTier], modes: [String]) async {
        let out = folder.appendingPathComponent("results.jsonl")
        FileManager.default.createFile(atPath: out.path, contents: nil)
        let handle = try! FileHandle(forWritingTo: out)
        let clips = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".wav") }.sorted() ?? []
        // `-modes apple`: Apple's on-device model, for every clip whose language it has, whatever the tiers.
        if modes.contains("apple"), #available(macOS 26.0, *) {
            for clip in clips {
                let lang = String(clip.split(separator: "-")[0])
                guard let locale = await AppleSpeech.locale(for: lang) else { continue }
                let pcm = readWav(folder.appendingPathComponent(clip))
                let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
                let started = Date()
                var text: String
                do {
                    if !(await AppleSpeech.isInstalled(locale)) { try await AppleSpeech.install(locale) }
                    text = try await AppleSpeech.transcribe(floats, locale: locale)
                } catch { text = "(failed: \(error.localizedDescription))" }
                let row: [String: Any] = ["clip": clip, "lang": lang, "tier": "apple", "mode": "whole", "text": text, "seconds": Date().timeIntervalSince(started)]
                handle.write(try! JSONSerialization.data(withJSONObject: row)); handle.write("\n".data(using: .utf8)!)
                NSLog("[bench] apple %@: %@", clip, text)
            }
        }
        for tier in tiers where modes != ["apple"] {
            for clip in clips {
                let lang = String(clip.split(separator: "-")[0])
                guard OfflineCatalog.shared.supports(tier, language: lang),
                      let package = OfflineCatalog.shared.package(tier, language: lang), package.tier == tier,
                      OfflineModelStore.shared.isInstalled(package) else { continue }
                let pcm = readWav(folder.appendingPathComponent(clip))
                for mode in modes {
                    let started = Date()
                    let text: String
                    switch mode {
                    case "whole": text = await whole(pcm, package: package, language: lang)
                    default: text = await session(pcm, tier: tier, language: lang, dictation: mode == "dictate")
                    }
                    let row: [String: Any] = ["clip": clip, "lang": lang, "tier": tier.rawValue, "mode": mode, "text": text,
                                              "seconds": Date().timeIntervalSince(started)]
                    handle.write(try! JSONSerialization.data(withJSONObject: row))
                    handle.write("\n".data(using: .utf8)!)
                    NSLog("[bench] %@ %@ %@: %@", tier.rawValue, mode, clip, text)
                }
            }
        }
        try? handle.close()
    }

    private static func readWav(_ url: URL) -> Data {
        guard let d = try? Data(contentsOf: url), d.count > 44 else { return Data() }
        var offset = 12
        while offset + 8 < d.count {
            let id = String(decoding: d[offset..<offset + 4], as: UTF8.self)
            let size = Int(d[offset + 4]) | Int(d[offset + 5]) << 8 | Int(d[offset + 6]) << 16 | Int(d[offset + 7]) << 24
            if id == "data" { return Data(d[(offset + 8)..<min(d.count, offset + 8 + size)]) }
            offset += 8 + size
        }
        return Data()
    }

    /// Runs a session the way the app does: audio in 100 ms pieces at real-time pace, then `finish()` as when the key is let go.
    private static func session(_ pcm: Data, tier: OfflineTier, language: String, dictation: Bool) async -> String {
        var text = ""
        var started = false
        var closed = false
        let options = SttOptions(apiKey: "", language: Languages.byId(language), speed: .balanced, style: .native, offlineTier: tier,
                                 forDictation: dictation)
        let handlers = SttHandlers(onStarted: { started = true }, onDelta: { text += $0 }, onError: { NSLog("[bench] error: %@", $0) },
                                   onClose: { closed = true })
        let live = makeSession(provider: .offline, options: options, handlers: handlers)
        var waited = 0
        while !started && !closed && waited < 600 { try? await Task.sleep(for: .milliseconds(50)); waited += 1 }
        let piece = 3200
        var pos = 0
        while pos < pcm.count {
            live.sendAudio(Data(pcm[(pcm.startIndex + pos)..<min(pcm.endIndex, pcm.startIndex + pos + piece)]))
            pos += piece
            // Dictation only keeps the audio until the key is let go, so its timing does not matter and it can be fed at once.
            if dictation { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(100)) }
        }
        // As in the app: the key is let go, the last audio arrives within 150 ms, then the session is told to finish.
        try? await Task.sleep(for: .milliseconds(150))
        live.finish()
        let deadline = Date().addingTimeInterval(live.finishGrace)
        while !closed && Date() < deadline { try? await Task.sleep(for: .milliseconds(50)) }
        live.close()
        return text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// The model reading the whole clip at once.
    private static func whole(_ pcm: Data, package: OfflinePackage, language: String) async -> String {
        let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        let directory = OfflineModelStore.directory(package.id)
        if package.tier == .lite {
            return await withCheckedContinuation { done in
                LiteEngine.shared.load(package: package, directory: directory) { _ in
                    done.resume(returning: LiteEngine.shared.transcribeWhole(floats, language: language))
                }
            }
        }
        return await withCheckedContinuation { done in
            OfflineEngine.shared.load(package: package, language: language, directory: directory) { result in
                guard case .success(let decoder) = result else { done.resume(returning: "(load failed)"); return }
                done.resume(returning: (try? decoder.transcribe(floats, language: language)) ?? "(failed)")
            }
        }
    }
}
#endif
