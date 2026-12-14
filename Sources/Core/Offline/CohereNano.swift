// Cohere Transcribe 2 Nano, run through Core ML.
//
// The model is Cohere's cohere-transcribe-2.0-nano (Apache-2.0), converted to Core ML by Whisper Notes
// (https://github.com/WhisperNotesHQ/cohere-transcribe-2-nano-coreml, Apache-2.0, Copyright 2026 Whisper Notes). The mel features,
// the way the four Core ML models are chained, the decoder cache and the detokenizer below are a port of that repository's example
// host (`example/Sources/Audio.swift`, `Model.swift`, `Text.swift`), reduced to plain transcription: no word timestamps and no
// draft verification. Changes: errors are `CohereNano.Failure`, long recordings are split at pauses, and a window that runs out of
// room is split and read again. Licensed under the Apache License, Version 2.0; see https://www.apache.org/licenses/LICENSE-2.0

import Accelerate
import CoreML
import Foundation

/// Where the model lives and what it needs. This file knows nothing else about the app, so it can be tested on its own.
enum CohereNano {
    /// The folder under the offline models folder.
    static let folderName = "english-cohere-nano"

    /// What a complete install holds: three compiled Core ML models and the three small files the host reads.
    static let requiredFiles = ["CohereEncoder.mlmodelc", "NanoCrossKV.mlmodelc", "NanoDecoderStep.mlmodelc",
                                "tokenizer.json", "cohere_v2.json", "mel_filters.bin"]

    static func isInstalled(in directory: URL) -> Bool {
        requiredFiles.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    /// The longest stretch the model reads at once (35 s at 16 kHz), and the shortest (20 ms).
    static let maxSamples = 560_000
    static let minSamples = 320
    static let sampleRate = 16_000
}

/// How much of the fixed-size input a stretch of audio fills. The model takes 5, 15 or 35 seconds; the shortest that fits is used.
struct CohereWindow {
    let frames: Int
    let slots: Int
    var validEncoder: Int { (frames + 7) / 8 }
    var encoderSlots: Int { (slots + 7) / 8 }

    init(samples: Int) throws {
        guard (CohereNano.minSamples...CohereNano.maxSamples).contains(samples) else {
            throw CohereNano.Failure("The recording is outside 20 ms to 35 s for the Cohere model.")
        }
        let n = samples / 160
        frames = n
        slots = n <= 501 ? 501 : (n <= 1501 ? 1501 : 3501)
    }
}

/// Cuts a long recording into stretches the model can read, at the quietest moment near each cut so no word is split.
enum CohereChunker {
    /// A stretch is at most this long, so there is room for the model's own limit.
    static let target = 33 * CohereNano.sampleRate
    /// The cut is looked for in this much of the end of a stretch.
    static let search = 5 * CohereNano.sampleRate
    private static let block = CohereNano.sampleRate / 10

    static func split(_ audio: [Float]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var start = 0
        while audio.count - start > CohereNano.maxSamples {
            let cut = quietest(audio, from: start + target - search, to: start + target)
            ranges.append(start..<cut)
            start = cut
        }
        if audio.count - start > 0 { ranges.append(start..<audio.count) }
        return ranges
    }

    /// The start of the quietest tenth of a second in [from, to), the place to cut.
    static func quietest(_ audio: [Float], from: Int, to: Int) -> Int {
        let end = min(to, audio.count)
        var best = end, bestEnergy = Float.greatestFiniteMagnitude
        var i = max(0, from)
        while i + block <= end {
            var energy: Float = 0
            audio.withUnsafeBufferPointer { buffer in
                vDSP_svesq(buffer.baseAddress! + i, 1, &energy, vDSP_Length(block))
            }
            if energy < bestEnergy { bestEnergy = energy; best = i + block / 2 }
            i += block
        }
        return best
    }
}

/// Mel-spectrogram features, exactly as the model was built to be fed them.
struct CohereFrontend {
    private let filters: [Float]
    private static let tap: [Float] = (0..<512).map { bin in
        let k = bin - 56
        guard k >= 0 && k < 400 else { return 0 }
        let angle = (2 * Float.pi) * Float(k) / 399
        return (1 - cosf(angle)) / 2
    }

    init(directory: URL) throws {
        let raw = try Data(contentsOf: directory.appendingPathComponent("mel_filters.bin"))
        guard raw.count == 128 * 257 * MemoryLayout<Float>.size else { throw CohereNano.Failure("The Cohere mel filters are the wrong size.") }
        var matrix = [Float](repeating: 0, count: 128 * 257)
        _ = matrix.withUnsafeMutableBytes { raw.copyBytes(to: $0) }
        guard matrix.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw CohereNano.Failure("The Cohere mel filters are damaged.") }
        var byBin = [Float](repeating: 0, count: matrix.count)
        vDSP_mtrans(matrix, 1, &byBin, 1, 257, 128)
        filters = byBin
    }

    static func power(_ audio: [Float], window: CohereWindow) throws -> [Float] {
        guard audio.count / 160 == window.frames, audio.allSatisfy(\.isFinite),
              let fft = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)) else {
            throw CohereNano.Failure("The audio could not be prepared for the Cohere model.")
        }
        defer { vDSP_destroy_fftsetup(fft) }
        var padded = [Float](repeating: 0, count: audio.count + 512)
        padded[256] = audio[0]
        for j in 1..<audio.count { padded[256 + j] = audio[j] - 0.97 * audio[j - 1] }

        var spectrum = [Float](repeating: 0, count: (window.frames + 1) * 257)
        var scratch = [Float](repeating: 0, count: 512)
        scratch.withUnsafeMutableBufferPointer { storage in
            let even = storage.baseAddress!
            let odd = even.advanced(by: 256)
            var packed = DSPSplitComplex(realp: even, imagp: odd)
            for t in 0...window.frames {
                let origin = 160 * t
                for pair in 0..<256 {
                    let j = 2 * pair
                    even[pair] = padded[origin + j] * tap[j]
                    odd[pair] = padded[origin + j + 1] * tap[j + 1]
                }
                vDSP_fft_zrip(fft, &packed, 1, 9, FFTDirection(kFFTDirection_Forward))
                // vDSP packs DC and Nyquist together and doubles the real FFT.
                let row = 257 * t
                let nyquist = odd[0] / 2
                odd[0] = 0
                for bin in 0..<256 {
                    let a = even[bin] / 2
                    let b = odd[bin] / 2
                    spectrum[row + bin] = a * a + b * b
                }
                spectrum[row + 256] = nyquist * nyquist
            }
        }
        return spectrum
    }

    func features(_ audio: [Float], window: CohereWindow) throws -> [Float] {
        let spectrum = try Self.power(audio, window: window)
        let n = window.frames
        var mel = [Float](repeating: 0, count: (n + 1) * 128)
        vDSP_mmul(spectrum, 1, filters, 1, &mel, 1, vDSP_Length(n + 1), 128, 257)
        mel.removeLast(128)
        for i in mel.indices { mel[i] = logf(mel[i] + 0x1p-24) }
        for band in 0..<128 {
            var total: Float = 0
            for t in 0..<n { total += mel[t * 128 + band] }
            let mean = total / Float(n)
            var energy: Float = 0
            for t in 0..<n {
                let delta = mel[t * 128 + band] - mean
                energy += delta * delta
            }
            let gain: Float = 1 / ((energy / Float(n - 1)).squareRoot() + 0.00001)
            for t in 0..<n {
                let index = t * 128 + band
                mel[index] = (mel[index] - mean) * gain
            }
        }
        guard mel.allSatisfy(\.isFinite) else { throw CohereNano.Failure("The Cohere features were not finite.") }
        return mel
    }
}

/// Token ids to text, and the prompt that starts a read.
struct CohereVocabulary {
    private struct File: Decodable {
        struct BPE: Decodable { let vocab: [String: Int] }
        struct Added: Decodable { let id: Int; let special: Bool }
        let model: BPE
        let added_tokens: [Added]
    }
    private struct Config: Decodable {
        struct Tokens: Decodable {
            let languages: [String: Int]
            let transcript_modes: [String: Int]
            let eos: Int
        }
        let tokens: Tokens
    }

    private let languages: [String: Int]
    private let pieces: [String]
    private let special: Set<Int>

    init(directory: URL) throws {
        let decoder = JSONDecoder()
        let file = try decoder.decode(File.self, from: Data(contentsOf: directory.appendingPathComponent("tokenizer.json")))
        let config = try decoder.decode(Config.self, from: Data(contentsOf: directory.appendingPathComponent("cohere_v2.json")))
        let vocab = file.model.vocab
        let reserved = Set(file.added_tokens.filter(\.special).map(\.id))
        let start = ["▁", "<|startofcontext|>", "<|startoftranscript|>", "<|pnc|>", "<|verbatim|>"]
        guard vocab.count == 16384, Set(vocab.values) == Set(0..<16384),
              start.compactMap({ vocab[$0] }) == [13764, 7, 4, 5, 221],
              config.tokens.eos == 3, config.tokens.transcript_modes["verbatim"] == 221,
              config.tokens.languages["en"] != nil else {
            throw CohereNano.Failure("These are not the Cohere Nano tokenizer files this version of Nativity expects.")
        }
        var table = [String](repeating: "", count: vocab.count)
        for (piece, id) in vocab { table[id] = piece }
        pieces = table
        special = reserved
        languages = config.tokens.languages
    }

    /// Start of transcript, punctuation on, verbatim (the clean-up that follows handles fillers), then the language.
    func prompt(_ language: String) throws -> [Int] {
        guard let id = languages[language] else { throw CohereNano.Failure("The Cohere model has no language \(language).") }
        return [13764, 7, 4, 5, 221, id]
    }

    func decode(_ ids: [Int]) throws -> String {
        var text = ""
        var bytes = [UInt8]()
        func flush() throws {
            guard !bytes.isEmpty else { return }
            guard let decoded = String(bytes: bytes, encoding: .utf8) else { throw CohereNano.Failure("The Cohere text was cut in the middle of a character.") }
            text += decoded
            bytes.removeAll(keepingCapacity: true)
        }
        for id in ids {
            guard pieces.indices.contains(id) else { throw CohereNano.Failure("The Cohere model gave an unknown token.") }
            if special.contains(id) { continue }
            let piece = pieces[id]
            if piece.utf8.count == 6, piece.hasPrefix("<0x"), piece.hasSuffix(">"), let byte = UInt8(piece.dropFirst(3).dropLast(), radix: 16) {
                bytes.append(byte)
            } else {
                try flush()
                text += piece.replacingOccurrences(of: "▁", with: " ")
            }
        }
        try flush()
        // The first piece carries a word-start space the text does not want.
        if text.utf8.first == 32 { text.removeFirst() }
        return text
    }
}

// MARK: Core ML plumbing

private func zeros(_ dims: [Int], _ type: MLMultiArrayDataType) throws -> MLMultiArray {
    let result = try MLMultiArray(shape: dims.map { NSNumber(value: $0) }, dataType: type)
    var step = 1
    for i in dims.indices.reversed() {
        guard dims[i] == 1 || result.strides[i].intValue == step else { throw CohereNano.Failure("Core ML used an unexpected layout.") }
        step *= dims[i]
    }
    memset(result.dataPointer, 0, step * (type == .float16 ? 2 : 4))
    return result
}

private func output(_ result: MLFeatureProvider, _ name: String, _ dims: [Int], type: MLMultiArrayDataType = .float16) throws -> MLMultiArray {
    guard let tensor = result.featureValue(for: name)?.multiArrayValue, tensor.dataType == type, tensor.shape.map(\.intValue) == dims else {
        throw CohereNano.Failure("The Cohere model gave an unexpected result (\(name)).")
    }
    return tensor
}

private func predict(_ model: MLModel, _ inputs: [String: MLMultiArray]) throws -> MLFeatureProvider {
    try model.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs.mapValues { MLFeatureValue(multiArray: $0) }))
}

private func argmax(_ logits: MLMultiArray) throws -> Int {
    let stride = logits.strides[1].intValue
    return try withExtendedLifetime(logits) {
        let data = logits.dataPointer.assumingMemoryBound(to: Float.self)
        var best = 0
        for id in 0..<16384 {
            let value = data[id * stride]
            guard value.isFinite else { throw CohereNano.Failure("The Cohere model gave a bad score.") }
            if value > data[best * stride] { best = id }
        }
        return best
    }
}

/// The decoder's memory of what it has written so far, for one read.
private struct DecoderCache {
    let keys: MLMultiArray
    let values: MLMultiArray

    init() throws {
        keys = try zeros([4, 4, 351, 128], .float16)
        values = try zeros([4, 4, 351, 128], .float16)
    }

    /// The first call writes the six prompt positions; each later call writes one.
    private func append(_ chunk: MLMultiArray, to cache: MLMultiArray, position: Int) throws {
        let count = position == 0 ? 6 : 1
        guard (0...351).contains(position), chunk.shape.map(\.intValue) == [4, 4, count, 128], chunk.dataType == .float16 else {
            throw CohereNano.Failure("The Cohere decoder gave an unexpected update.")
        }
        if position == 351 { return }
        let strides = chunk.strides.map(\.intValue)
        try withExtendedLifetime((chunk, cache)) {
            let src = chunk.dataPointer.assumingMemoryBound(to: Float16.self)
            let dst = cache.dataPointer.assumingMemoryBound(to: Float16.self)
            for layer in 0..<4 {
                for head in 0..<4 {
                    for t in 0..<count {
                        let from = layer * strides[0] + head * strides[1] + t * strides[2]
                        let to = ((layer * 4 + head) * 351 + position + t) * 128
                        for k in 0..<128 {
                            let x = src[from + k * strides[3]]
                            guard x.isFinite else { throw CohereNano.Failure("The Cohere decoder gave a bad value.") }
                            dst[to + k] = x
                        }
                    }
                }
            }
        }
    }

    func consume(_ result: MLFeatureProvider, at position: Int) throws -> Int {
        let dims = [4, 4, position == 0 ? 6 : 1, 128]
        try append(output(result, "new_keys", dims), to: keys, position: position)
        try append(output(result, "new_values", dims), to: values, position: position)
        return try argmax(output(result, "logits", [1, 16384], type: .float32))
    }
}

/// The four steps of a read: the encoder, the cross-attention projection, the six-token prefill, then one token at a time.
private struct CohereRecognizer {
    private let encoder: MLModel
    private let projection: MLModel
    private let prefill: MLModel
    private let step: MLModel

    init(directory: URL) throws {
        func load(_ name: String, function: String? = nil) throws -> MLModel {
            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine
            if let function { config.functionName = function }
            return try MLModel(contentsOf: directory.appendingPathComponent(name, isDirectory: true), configuration: config)
        }
        encoder = try load("CohereEncoder.mlmodelc")
        projection = try load("NanoCrossKV.mlmodelc")
        prefill = try load("NanoDecoderStep.mlmodelc", function: "prefill")
        step = try load("NanoDecoderStep.mlmodelc", function: "main")
    }

    private func encode(_ mel: [Float], _ window: CohereWindow) throws -> [String: MLMultiArray] {
        guard mel.count == window.frames * 128 else { throw CohereNano.Failure("The Cohere features have the wrong length.") }
        let features = try zeros([1, window.slots, 128], .float32)
        let mask = try zeros([1, window.slots], .float32)
        mel.withUnsafeBufferPointer { values in
            features.dataPointer.assumingMemoryBound(to: Float.self).update(from: values.baseAddress!, count: values.count)
        }
        let maskData = mask.dataPointer.assumingMemoryBound(to: Float.self)
        for t in 0..<window.frames { maskData[t] = 1 }
        let encoded = try predict(encoder, ["features": features, "feature_mask": mask])
        let hidden = try output(encoded, "encoder_hidden", [1, window.encoderSlots, 768])
        let strides = hidden.strides.map(\.intValue)
        let padded = try zeros([1, 438, 768], .float16)
        try withExtendedLifetime(hidden) {
            let src = hidden.dataPointer.assumingMemoryBound(to: Float16.self)
            let dst = padded.dataPointer.assumingMemoryBound(to: Float16.self)
            for t in 0..<window.validEncoder {
                for c in 0..<768 {
                    let value = src[t * strides[1] + c * strides[2]]
                    guard value.isFinite else { throw CohereNano.Failure("The Cohere encoder gave a bad value.") }
                    dst[t * 768 + c] = value
                }
            }
        }
        let cross = try predict(projection, ["encoder_hidden": padded])
        let bias = try zeros([1, 438], .float16)
        let biasData = bias.dataPointer.assumingMemoryBound(to: Float16.self)
        for t in window.validEncoder..<438 { biasData[t] = -10000 }
        return [
            "cross_keys": try output(cross, "cross_keys", [4, 8, 128, 438]),
            "cross_values": try output(cross, "cross_values", [4, 8, 438, 128]),
            "cross_bias": bias,
        ]
    }

    /// The token ids of one window, and whether it ran out of room before the model said it was done.
    func decode(_ mel: [Float], window: CohereWindow, prompt: [Int]) throws -> (ids: [Int], truncated: Bool) {
        guard prompt.count == 6 else { throw CohereNano.Failure("The Cohere prompt is the wrong length.") }
        let cross = try autoreleasepool { try encode(mel, window) }
        let state = try DecoderCache()
        let prefix = try zeros([6], .int32)
        let prefixData = prefix.dataPointer.assumingMemoryBound(to: Int32.self)
        for i in prompt.indices { prefixData[i] = Int32(prompt[i]) }
        var next = try autoreleasepool {
            var context = cross
            context["prompt"] = prefix
            return try state.consume(predict(prefill, context), at: 0)
        }
        let token = try zeros([1], .int32)
        let position = try zeros([1], .int32)
        var inputs = cross
        inputs["token"] = token
        inputs["position"] = position
        inputs["self_keys"] = state.keys
        inputs["self_values"] = state.values
        var ids = [Int]()
        for p in 6...351 {
            if next == 3 { break }
            ids.append(next)
            token.dataPointer.assumingMemoryBound(to: Int32.self)[0] = Int32(next)
            position.dataPointer.assumingMemoryBound(to: Int32.self)[0] = Int32(p)
            next = try autoreleasepool { try state.consume(predict(step, inputs), at: p) }
        }
        if next != 3 { ids.append(next) }
        return (ids, next != 3)
    }
}

/// Reads speech into text with the Cohere Nano models in `directory`. Not thread-safe: use it from one queue.
final class CohereTranscriber {
    private let frontend: CohereFrontend
    private let vocabulary: CohereVocabulary
    private let recognizer: CohereRecognizer
    private let prompt: [Int]

    init(directory: URL, language: String = "en") throws {
        guard CohereNano.isInstalled(in: directory) else { throw CohereNano.Failure("The Cohere model is not installed.") }
        frontend = try CohereFrontend(directory: directory)
        vocabulary = try CohereVocabulary(directory: directory)
        recognizer = try CohereRecognizer(directory: directory)
        prompt = try vocabulary.prompt(language)
    }

    /// The words in a recording of any length (16 kHz mono). A recording with no sound at all gives an empty string.
    func transcribe(_ audio: [Float]) throws -> String {
        guard audio.count >= CohereNano.minSamples else { return "" }
        // Digital silence (every sample exactly zero) has nothing to read; the model would make words up.
        if audio.allSatisfy({ ($0.bitPattern & 0x7fff_ffff) == 0 }) { return "" }
        var parts: [String] = []
        for range in CohereChunker.split(audio) {
            let text = try read(Array(audio[range]))
            if !text.isEmpty { parts.append(text) }
        }
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One stretch of at most 35 s. If the model fills its whole output without finishing, the stretch is cut in two and each half read.
    private func read(_ audio: [Float]) throws -> String {
        guard audio.count >= CohereNano.minSamples else { return "" }
        let window = try CohereWindow(samples: audio.count)
        let mel = try frontend.features(audio, window: window)
        let result = try recognizer.decode(mel, window: window, prompt: prompt)
        if result.truncated, audio.count > 4 * CohereNano.sampleRate {
            let cut = CohereChunker.quietest(audio, from: audio.count / 2 - CohereNano.sampleRate, to: audio.count / 2 + CohereNano.sampleRate)
            let left = try read(Array(audio[..<cut]))
            let right = try read(Array(audio[cut...]))
            return [left, right].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return try vocabulary.decode(result.ids).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
