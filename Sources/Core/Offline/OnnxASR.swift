import Accelerate
import Foundation
import OnnxRuntimeBindings

enum OfflineError: LocalizedError {
    case missingFile(String)
    case badOutput(String)
    case audioTooShort

    var errorDescription: String? {
        switch self {
        case .missingFile(let f): "The offline model is incomplete (\(f) is missing). Download it again in Settings."
        case .badOutput(let m): "The offline model gave an unexpected result (\(m))."
        case .audioTooShort: "That clip was too short to read."
        }
    }
}

/// One recognised word and when it was heard, in seconds from the start of the audio that was read.
struct TimedWord {
    let text: String
    let start: Double
    let end: Double
}

/// Something that turns a stretch of 16 kHz mono audio into words, each with its time. The models score every few
/// milliseconds of audio, so the time of each word is known exactly, which is what lets text be shown while someone is still talking.
protocol SpeechDecoder: AnyObject {
    func words(_ pcm: [Float], language: String) throws -> [TimedWord]
}

extension SpeechDecoder {
    func transcribe(_ pcm: [Float], language: String) throws -> String {
        try words(pcm, language: language).map(\.text).joined(separator: " ")
    }
}

enum OnnxEnvironment {
    private static let created = Result { try ORTEnv(loggingLevel: .warning) }
    /// The one shared environment, made the first time it is asked for. If it cannot be made, the load that asked fails with an error
    /// (the language shows as unavailable) instead of the app crashing.
    static var shared: ORTEnv { get throws { try created.get() } }

    /// Heavier graph optimisation can copy the weights, which costs memory; this is adjustable so it can be measured.
    nonisolated(unsafe) static var graphLevel: ORTGraphOptimizationLevel = .all
    /// Not pre-packing the weights saves roughly 0.4 GB on the big model with no measurable slowdown, which matters on a phone.
    nonisolated(unsafe) static var extraConfig: [String: String] = [
        "session.use_device_allocator_for_initializers": "1",
        "session.disable_prepacking": "1",
    ]

    /// Sessions are created with the options that suit a phone: a few threads (the big cores), and the usual graph optimisations.
    static func options(threads: Int) throws -> ORTSessionOptions {
        let o = try ORTSessionOptions()
        try o.setIntraOpNumThreads(Int32(threads))
        try o.setGraphOptimizationLevel(graphLevel)
        for (key, value) in extraConfig { try o.addConfigEntry(withKey: key, value: value) }
        return o
    }
}

private func floatTensor(_ values: [Float], shape: [Int]) throws -> ORTValue {
    let data = values.withUnsafeBufferPointer { NSMutableData(bytes: $0.baseAddress, length: $0.count * MemoryLayout<Float>.size) }
    return try ORTValue(tensorData: data, elementType: .float, shape: shape.map { NSNumber(value: $0) })
}

private func int64Tensor(_ value: Int64) throws -> ORTValue {
    var v = value
    let data = NSMutableData(bytes: &v, length: MemoryLayout<Int64>.size)
    return try ORTValue(tensorData: data, elementType: .int64, shape: [1])
}

/// Greedy CTC decoding: take the best token in every frame, merge repeats, drop the blank, and join the pieces into words.
/// A token that starts with the word-break mark begins a new word. Each word keeps the frames it spans, turned into seconds.
func collapseCTC(_ best: [Int], blank: Int, tokens: [String], secondsPerFrame: Double) -> [TimedWord] {
    var words: [TimedWord] = []
    var current = ""
    var start = 0
    var last = 0
    var previous = -1
    func flush() {
        let text = current.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { words.append(TimedWord(text: text, start: Double(start) * secondsPerFrame, end: Double(last + 1) * secondsPerFrame)) }
        current = ""
    }
    for (i, id) in best.enumerated() {
        defer { previous = id }
        if id == previous || id == blank || id >= tokens.count { continue }
        let token = tokens[id]
        if token.hasPrefix("\u{2581}") {
            flush()
            start = i
            current = String(token.dropFirst())
        } else {
            if current.isEmpty { start = i }
            current += token
        }
        last = i
    }
    flush()
    return words
}

/// Index of the largest value in each row of a (rows x columns) float matrix.
private func rowArgmax(_ p: UnsafePointer<Float>, rows: Int, columns: Int) -> [Int] {
    var out = [Int](repeating: 0, count: rows)
    for r in 0..<rows {
        var value: Float = 0
        var index: vDSP_Length = 0
        vDSP_maxvi(p + r * columns, 1, &value, &index, vDSP_Length(columns))
        out[r] = Int(index)
    }
    return out
}

// MARK: - Quick: one small model per language

/// The small per-language model (about 140 MB). One ONNX file maps features straight to token scores.
final class QuickDecoder: SpeechDecoder {
    private let session: ORTSession
    private let frontend: MelFrontend
    private let tokens: [String]
    private let language: String

    init(directory: URL, language: String, frontend: MelFrontend, threads: Int) throws {
        let modelPath = directory.appendingPathComponent("model.int8.onnx").path
        let vocabURL = directory.appendingPathComponent("vocab.txt")
        guard FileManager.default.fileExists(atPath: modelPath) else { throw OfflineError.missingFile("model.int8.onnx") }
        guard let vocabText = try? String(contentsOf: vocabURL, encoding: .utf8) else { throw OfflineError.missingFile("vocab.txt") }
        // Each line is "token id"; the last id is the CTC blank.
        var byId: [Int: String] = [:]
        for line in vocabText.split(separator: "\n") {
            guard let space = line.lastIndex(of: " "), let id = Int(line[line.index(after: space)...]) else { continue }
            byId[id] = String(line[..<space])
        }
        guard let last = byId.keys.max() else { throw OfflineError.missingFile("vocab.txt") }
        tokens = (0...last).map { byId[$0] ?? "" }
        session = try ORTSession(env: OnnxEnvironment.shared, modelPath: modelPath, sessionOptions: OnnxEnvironment.options(threads: threads))
        self.frontend = frontend
        self.language = language
    }

    func words(_ pcm: [Float], language: String) throws -> [TimedWord] {
        guard let (feats, frames) = frontend.features(pcm) else { throw OfflineError.audioTooShort }
        let out = try session.run(
            withInputs: ["audio_signal": try floatTensor(feats, shape: [1, MelFrontend.bands, frames]), "length": try int64Tensor(Int64(frames))],
            outputNames: ["logprobs"], runOptions: nil)
        guard let scores = out["logprobs"] else { throw OfflineError.badOutput("no scores") }
        let shape = try scores.tensorTypeAndShapeInfo().shape.map { $0.intValue }
        guard shape.count == 3, shape[2] == tokens.count else { throw OfflineError.badOutput("shape \(shape)") }
        let data = try scores.tensorData() as Data
        let best = data.withUnsafeBytes { rowArgmax($0.bindMemory(to: Float.self).baseAddress!, rows: shape[1], columns: shape[2]) }
        return collapseCTC(best, blank: tokens.count - 1, tokens: tokens, secondsPerFrame: Double(pcm.count) / 16000 / Double(max(1, shape[1])))
    }
}

// MARK: - Accurate: the big multilingual model

/// The multilingual 600M model (about 680 MB). An encoder and a CTC head are shared by all 22 languages; each language
/// picks its own 257 columns out of the shared output and its own token list.
final class AccurateDecoder: SpeechDecoder {
    private let encoder: ORTSession
    private let ctc: ORTSession
    private let frontend: MelFrontend
    private let vocab: [String: [String]]
    private let columns: [String: [Int]]

    init(directory: URL, frontend: MelFrontend, threads: Int) throws {
        func path(_ name: String) throws -> String {
            let p = directory.appendingPathComponent(name).path
            guard FileManager.default.fileExists(atPath: p) else { throw OfflineError.missingFile(name) }
            return p
        }
        let options = try OnnxEnvironment.options(threads: threads)
        encoder = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("encoder.onnx"), sessionOptions: options)
        ctc = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("ctc_decoder.onnx"), sessionOptions: options)
        self.frontend = frontend
        vocab = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: URL(fileURLWithPath: try path("vocab.json"))))
        // The masks are one true/false flag per output column; keeping only the indices that are true is much smaller.
        let masks = try JSONDecoder().decode([String: [Bool]].self, from: Data(contentsOf: URL(fileURLWithPath: try path("language_masks.json"))))
        columns = masks.mapValues { flags in flags.enumerated().compactMap { $0.element ? $0.offset : nil } }
    }

    func words(_ pcm: [Float], language: String) throws -> [TimedWord] {
        guard let tokens = vocab[language], let cols = columns[language], cols.count == tokens.count else { throw OfflineError.badOutput("language \(language)") }
        guard let (feats, frames) = frontend.features(pcm) else { throw OfflineError.audioTooShort }
        let encoded = try encoder.run(
            withInputs: ["audio_signal": try floatTensor(feats, shape: [1, MelFrontend.bands, frames]), "length": try int64Tensor(Int64(frames))],
            outputNames: ["outputs"], runOptions: nil)
        guard let hidden = encoded["outputs"] else { throw OfflineError.badOutput("no encoder output") }
        let scored = try ctc.run(withInputs: ["encoder_output": hidden], outputNames: ["logprobs"], runOptions: nil)
        guard let scores = scored["logprobs"] else { throw OfflineError.badOutput("no scores") }
        let shape = try scores.tensorTypeAndShapeInfo().shape.map { $0.intValue }
        guard shape.count == 3 else { throw OfflineError.badOutput("shape \(shape)") }
        let rows = shape[1], width = shape[2]
        let data = try scores.tensorData() as Data
        // Only this language's columns matter; the best of them is the same before or after a softmax.
        let best: [Int] = data.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: Float.self).baseAddress!
            return (0..<rows).map { r in
                var top = 0
                var topValue = -Float.infinity
                for (i, c) in cols.enumerated() where p[r * width + c] > topValue { topValue = p[r * width + c]; top = i }
                return top
            }
        }
        return collapseCTC(best, blank: tokens.count - 1, tokens: tokens, secondsPerFrame: Double(pcm.count) / 16000 / Double(max(1, rows)))
    }
}
