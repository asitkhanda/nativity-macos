// NVIDIA Parakeet TDT 0.6B v2, run through Core ML.
//
// The model is NVIDIA's parakeet-tdt-0.6b-v2 (CC BY 4.0), converted to Core ML by FluidInference
// (https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml, CC BY 4.0). The four models are chained here the way the
// Token-and-Duration Transducer is meant to be: the preprocessor makes the mel features, the encoder turns them into one vector per
// 80 ms, and the decoder and joint models pick, frame by frame, a word piece and how many frames to skip.

import CoreML
import Foundation

/// Where the model lives and what it needs.
enum ParakeetCoreML {
    /// What a complete install holds: four compiled Core ML models and the word-piece list.
    static let requiredFiles = ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecision.mlmodelc", "parakeet_vocab.json"]

    static func isInstalled(in directory: URL) -> Bool {
        requiredFiles.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static let sampleRate = 16_000
    /// The models take a fixed 15 seconds of audio; a shorter stretch is padded with silence, a longer one is read in pieces.
    static let window = 15 * sampleRate
    /// The shortest recording worth reading (20 ms).
    static let minSamples = 320
    /// The decoder's "nothing here" token.
    private static let blank = 1024
    /// A guard against a model that keeps emitting words without moving on (see `Transcriber.read`).
    private static let maxSymbolsPerFrame = 10
    private static let hidden = 640

    /// Reads speech into text with the Parakeet models in a folder. Not thread-safe: use it from one queue.
    final class Transcriber {
        private let preprocessor: MLModel
        private let encoder: MLModel
        private let decoder: MLModel
        private let joint: MLModel
        private let vocabulary: [Int: String]

        init(directory: URL) throws {
            guard ParakeetCoreML.isInstalled(in: directory) else { throw Failure("The Parakeet model is not installed.") }
            func load(_ name: String) throws -> MLModel {
                let config = MLModelConfiguration()
                config.computeUnits = .cpuAndNeuralEngine
                return try MLModel(contentsOf: directory.appendingPathComponent(name, isDirectory: true), configuration: config)
            }
            preprocessor = try load("Preprocessor.mlmodelc")
            encoder = try load("Encoder.mlmodelc")
            decoder = try load("Decoder.mlmodelc")
            joint = try load("JointDecision.mlmodelc")
            let data = try Data(contentsOf: directory.appendingPathComponent("parakeet_vocab.json"))
            guard let table = try JSONSerialization.jsonObject(with: data) as? [String: String] else { throw Failure("The Parakeet word list is unreadable.") }
            var words: [Int: String] = [:]
            for (key, value) in table { if let id = Int(key) { words[id] = value } }
            vocabulary = words
        }

        /// The words in a recording of any length (16 kHz mono). A recording with no sound at all gives an empty string.
        func transcribe(_ audio: [Float]) throws -> String {
            guard audio.count >= ParakeetCoreML.minSamples else { return "" }
            // Digital silence (every sample exactly zero) has nothing to read; the model would make words up.
            if audio.allSatisfy({ ($0.bitPattern & 0x7fff_ffff) == 0 }) { return "" }
            let cuts = Self.cutPoints(audio)
            var parts: [String] = []
            for index in 0..<(cuts.count - 1) {
                let text = try read(Array(audio[cuts[index]..<cuts[index + 1]]))
                if !text.isEmpty { parts.append(text) }
            }
            return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// Where to cut a long recording: the quietest tenth of a second in the last three seconds that fit in a window, so no word is split.
        static func cutPoints(_ audio: [Float]) -> [Int] {
            var cuts = [0]
            let block = ParakeetCoreML.sampleRate / 10
            while audio.count - cuts.last! > ParakeetCoreML.window {
                let start = cuts.last!
                var best = start + ParakeetCoreML.window
                var bestEnergy = Float.greatestFiniteMagnitude
                var position = start + ParakeetCoreML.window - 3 * ParakeetCoreML.sampleRate
                while position + block <= start + ParakeetCoreML.window {
                    var energy: Float = 0
                    for i in position..<(position + block) { energy += audio[i] * audio[i] }
                    if energy < bestEnergy { bestEnergy = energy; best = position + block / 2 }
                    position += block / 4
                }
                cuts.append(best)
            }
            cuts.append(audio.count)
            return cuts
        }

        private func array(_ shape: [Int], _ type: MLMultiArrayDataType = .float32) throws -> MLMultiArray {
            try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: type)
        }

        private func run(_ model: MLModel, _ inputs: [String: MLMultiArray]) throws -> MLFeatureProvider {
            try model.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs))
        }

        private func output(_ result: MLFeatureProvider, _ name: String) throws -> MLMultiArray {
            guard let array = result.featureValue(for: name)?.multiArrayValue else { throw Failure("The Parakeet model gave no \(name).") }
            return array
        }

        /// One stretch of at most 15 s.
        private func read(_ chunk: [Float]) throws -> String {
            let window = ParakeetCoreML.window
            let audio = try array([1, window])
            let samples = audio.dataPointer.bindMemory(to: Float.self, capacity: window)
            for i in 0..<window { samples[i] = i < chunk.count ? chunk[i] : 0 }
            let length = try array([1], .int32); length[0] = NSNumber(value: chunk.count)

            let features = try run(preprocessor, ["audio_signal": audio, "audio_length": length])
            let encoded = try run(encoder, ["mel": try output(features, "mel"), "mel_length": try output(features, "mel_length")])
            let frames = try output(encoded, "encoder")
            let count = try output(encoded, "encoder_length")[0].intValue
            let strides = frames.strides.map { $0.intValue }   // [1, hidden, time]
            let width = frames.shape[1].intValue

            var h = try array([2, 1, ParakeetCoreML.hidden]), c = try array([2, 1, ParakeetCoreML.hidden])
            for i in 0..<(2 * ParakeetCoreML.hidden) { h[i] = 0; c[i] = 0 }
            func advance(_ token: Int) throws -> MLMultiArray {
                let target = try array([1, 1], .int32); target[0] = NSNumber(value: token)
                let targetLength = try array([1], .int32); targetLength[0] = 1
                let result = try run(decoder, ["targets": target, "target_length": targetLength, "h_in": h, "c_in": c])
                h = try output(result, "h_out"); c = try output(result, "c_out")
                return try output(result, "decoder")
            }

            var decoderStep = try advance(ParakeetCoreML.blank)
            let step = try array([1, width, 1])
            let stepData = step.dataPointer.bindMemory(to: Float.self, capacity: width)
            var tokens: [Int] = []
            var frame = 0, symbols = 0
            while frame < count {
                if frames.dataType == .float16 {
                    let source = frames.dataPointer.bindMemory(to: Float16.self, capacity: frames.count)
                    for k in 0..<width { stepData[k] = Float(source[k * strides[1] + frame * strides[2]]) }
                } else {
                    let source = frames.dataPointer.bindMemory(to: Float.self, capacity: frames.count)
                    for k in 0..<width { stepData[k] = source[k * strides[1] + frame * strides[2]] }
                }
                let picked = try run(joint, ["encoder_step": step, "decoder_step": decoderStep])
                let token = try output(picked, "token_id")[0].intValue
                let skip = try output(picked, "duration")[0].intValue
                if token == ParakeetCoreML.blank {
                    frame += max(skip, 1); symbols = 0
                } else {
                    tokens.append(token)
                    decoderStep = try advance(token)
                    symbols += 1
                    frame += skip
                    if skip == 0 && symbols >= ParakeetCoreML.maxSymbolsPerFrame { frame += 1; symbols = 0 }
                }
            }
            let text = tokens.map { vocabulary[$0] ?? "" }.joined().replacingOccurrences(of: "▁", with: " ")
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

    }
}
