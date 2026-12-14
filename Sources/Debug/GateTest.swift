#if DEBUG
import Foundation
import TranscribeCpp

/// A test that is only in debug builds (`-gatetest`, with NV_GATE_DIR, NV_GATE_OUT and NV_VAD_MODEL in the environment). It reads every
/// 16 kHz clip in a folder with the SraVaani model in three ways and writes the text to a JSON file:
///  - whole: the clip in one go, no gate (the best case),
///  - energy: cut into phrases by the app's loudness gate (`SpeechSegmenter`), as live dictation does today,
///  - silero: cut into phrases by the Silero neural voice detector instead.
/// It exists to answer whether a better gate makes the Indian-language models write less junk for sounds that are not speech.
enum GateTest {
    @MainActor static func start(settings: AppSettings) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["NV_GATE_DIR"], let out = env["NV_GATE_OUT"], let vadPath = env["NV_VAD_MODEL"],
              let package = OfflineCatalog.shared.package(.vaani, language: "hi"), OfflineModelStore.shared.isInstalled(package) else {
            NSLog("GATETEST not started: missing environment or SraVaani model"); return
        }
        let directory = OfflineModelStore.shared.directory(package)
        OfflineEngine.shared.load(package: package, language: "hi", directory: directory) { result in
            guard case .success(let decoder) = result else { NSLog("GATETEST load failed"); return }
            do { try run(decoder: decoder, dir: dir, out: out, vadPath: vadPath) } catch { NSLog("GATETEST failed: %@", "\(error)") }
        }
    }

    private static func readWav(_ url: URL) -> [Float] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        var i = 12
        while i + 8 <= d.count {
            let id = String(decoding: d[i..<i + 4], as: UTF8.self)
            let size = Int(d[i + 4]) | Int(d[i + 5]) << 8 | Int(d[i + 6]) << 16 | Int(d[i + 7]) << 24
            if id == "data" { return d[(i + 8)..<min(d.count, i + 8 + size)].withUnsafeBytes { Array($0.bindMemory(to: Int16.self)).map { Float($0) / 32768 } } }
            i += 8 + size + (size & 1)
        }
        return []
    }

    private static func run(decoder: SpeechDecoder, dir: String, out: String, vadPath: String) throws {
        let vadModel = try Model(path: vadPath)
        let vad = try vadModel.vadSession()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".wav") }.sorted()
        var result: [String: Any] = [:]
        for file in files {
            let name = String(file.dropLast(4))
            let lang = String(name.prefix(2)) == "no" ? "hi" : String(name.prefix(2))
            let pcm = readWav(URL(fileURLWithPath: dir).appendingPathComponent(file))
            guard !pcm.isEmpty else { continue }
            func read(_ x: [Float]) -> String {
                guard x.count > 1600 else { return "" }
                return ((try? decoder.words(x, language: lang)) ?? []).map(\.text).joined(separator: " ")
            }

            let whole = read(pcm)

            // Today's path: 100 ms chunks through the loudness gate, then a second of quiet so the last phrase ends.
            let segmenter = SpeechSegmenter()
            var phrases: [[Float]] = []
            var padded = pcm + [Float](repeating: 0, count: 16000)
            var i = 0
            while i + 1600 <= padded.count { if let p = segmenter.feed(Array(padded[i..<i + 1600])) { phrases.append(p) }; i += 1600 }
            if let p = segmenter.flush() { phrases.append(p) }
            padded = []
            let energy = phrases.map(read).filter { !$0.isEmpty }.joined(separator: " ")

            // Silero: speech stretches, joined across gaps shorter than 0.5 s, 0.2 s kept either side, cut at 15 s.
            let segs = try vad.run(pcm, options: VadOptions(threshold: 0.5)).segments
            var spans: [(Int, Int)] = []
            for s in segs {
                let a = max(0, Int(s.startSample) - 3200), b = min(pcm.count, Int(s.endSample) + 3200)
                if let l = spans.last, a - l.1 < 8000 { spans[spans.count - 1].1 = b } else { spans.append((a, b)) }
            }
            var pieces: [[Float]] = []
            for (a, b) in spans { var s = a; while s < b { let e = min(b, s + 240_000); pieces.append(Array(pcm[s..<e])); s = e } }
            let silero = pieces.map(read).filter { !$0.isEmpty }.joined(separator: " ")

            result[name] = ["lang": lang, "seconds": pcm.count / 16000, "whole": whole, "energy": energy, "silero": silero,
                            "energy_phrases": phrases.count, "silero_pieces": pieces.count] as [String: Any]
            NSLog("GATETEST %@ done (%d of %d)", name, result.count, files.count)
        }
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: out))
        NSLog("GATETEST wrote %@", out)
    }
}
#endif
