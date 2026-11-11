import Foundation
import OnnxRuntimeBindings

/// Translates Indian-language text into English on the phone with IndicTrans2 (the 200M distilled model, int8, MIT licence).
/// One encoder pass, then greedy decoding that reuses the attention cache, as in the model's reference script.
final class IndicTranslator {
    struct Failure: Error { let message: String }

    private let encoder: ORTSession
    private let decoderFirst: ORTSession
    private let decoderNext: ORTSession
    private let srcTokenizer: BPETokenizer
    private let tgtTokenizer: BPETokenizer
    private let srcLimit: Int, tgtLimit: Int
    private let layers = 18
    private let pastNames: [String]                  // output order of the first decoder pass after the logits

    /// `directory` holds encoder_model.onnx(+.data), decoder_model.onnx, decoder_with_past_model.onnx, decoder_shared.onnx.data,
    /// tokenizer_src.json, tokenizer_tgt.json and tokenizer_meta.json.
    init(directory: URL, threads: Int) throws {
        func path(_ n: String) throws -> String {
            let u = directory.appendingPathComponent(n)
            guard FileManager.default.fileExists(atPath: u.path) else { throw Failure(message: "missing \(n)") }
            return u.path
        }
        let options = try OnnxEnvironment.options(threads: threads)
        encoder = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("encoder_model.onnx"), sessionOptions: options)
        decoderFirst = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("decoder_model.onnx"), sessionOptions: options)
        decoderNext = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("decoder_with_past_model.onnx"), sessionOptions: options)
        srcTokenizer = try BPETokenizer(jsonURL: directory.appendingPathComponent("tokenizer_src.json"))
        tgtTokenizer = try BPETokenizer(jsonURL: directory.appendingPathComponent("tokenizer_tgt.json"))
        let meta = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("tokenizer_meta.json"))) as? [String: Int] ?? [:]
        srcLimit = meta["src_dict_size"] ?? 122706
        tgtLimit = meta["tgt_dict_size"] ?? 32296
        pastNames = Array(try decoderFirst.outputNames().dropFirst())
    }

    /// What one translation produced, for checking and timing.
    struct Result {
        /// The translation: English for the Indian-language-to-English model, target-language text for the other.
        let text: String
        var english: String { text }
        let prefixed: String
        let sourceIds: [Int]
        let outputIds: [Int]
        let encoderMs: Double
        let decodeMs: Double
    }

    /// `language` is the app's language id (hi, bn, ...). Throws when the model has no such language.
    func translate(_ text: String, language: String, maxNewTokens: Int = 128) throws -> Result {
        try autoreleasepool { try translateOnce(text, language: language, maxNewTokens: maxNewTokens) }
    }

    /// English into one of the 22 languages. Only for the model that translates out of English.
    func translateFromEnglish(_ text: String, to language: String, maxNewTokens: Int = 128) throws -> Result {
        try autoreleasepool {
            guard let flores = IndicText.flores[language] else { throw Failure(message: "no translation model for \(language)") }
            let prepared = IndicText.preprocessEnglish(text, targetFlores: flores)
            return try generate(prepared.text, maxNewTokens: maxNewTokens) {
                IndicText.postprocessIndic($0, targetFlores: flores, placeholders: prepared.placeholders)
            }
        }
    }

    private func translateOnce(_ text: String, language: String, maxNewTokens: Int) throws -> Result {
        guard let flores = IndicText.flores[language] else { throw Failure(message: "no translation model for \(language)") }
        let prepared = IndicText.preprocess(text, flores: flores)
        return try generate(prepared.text, maxNewTokens: maxNewTokens) { IndicText.postprocessEnglish($0, placeholders: prepared.placeholders) }
    }

    /// Encodes the prepared text, decodes greedily, and finishes the output with `finish`.
    private func generate(_ preparedText: String, maxNewTokens: Int, finish: (String) -> String) throws -> Result {
        let ids = srcTokenizer.encode(preparedText).map { $0 < srcLimit ? $0 : 3 }
        let n = ids.count
        let t0 = Date()
        let inputIds = try tensor(ids.map(Int64.init), shape: [1, n])
        let mask = try tensor([Int64](repeating: 1, count: n), shape: [1, n])
        let enc = try encoder.run(withInputs: ["input_ids": inputIds, "attention_mask": mask], outputNames: ["last_hidden_state"], runOptions: nil)
        guard let hidden = enc["last_hidden_state"] else { throw Failure(message: "no encoder output") }
        let encoderMs = Date().timeIntervalSince(t0) * 1000

        let t1 = Date()
        var out = [2]
        var next: Int64 = 2
        var past: [String: ORTValue] = [:]
        // A translation is not much longer than its source; a loop that never ends stops here instead of using memory up to the limit.
        let limit = min(maxNewTokens, 2 * n + 16)
        for step in 0..<limit {
            let step_ids = try tensor([next], shape: [1, 1])
            let result: [String: ORTValue]
            if step == 0 {
                result = try decoderFirst.run(withInputs: ["input_ids": step_ids, "encoder_hidden_states": hidden, "encoder_attention_mask": mask],
                                              outputNames: Set(["logits"] + pastNames), runOptions: nil)
            } else {
                var feed: [String: ORTValue] = ["input_ids": step_ids, "encoder_attention_mask": mask]
                for i in 0..<layers {
                    feed["past_key_values.\(i).decoder.key"] = past[pastNames[i * 4]]
                    feed["past_key_values.\(i).decoder.value"] = past[pastNames[i * 4 + 1]]
                    feed["past_key_values.\(i).encoder.key"] = past[pastNames[i * 4 + 2]]
                    feed["past_key_values.\(i).encoder.value"] = past[pastNames[i * 4 + 3]]
                }
                result = try decoderNext.run(withInputs: feed, outputNames: Set(["logits"] + pastNames), runOptions: nil)
            }
            guard let logits = result["logits"] else { throw Failure(message: "no logits") }
            let shape = try logits.tensorTypeAndShapeInfo().shape.map(\.intValue)
            let vocab = shape.last ?? 0
            let data = try logits.tensorData() as Data
            let best = data.withUnsafeBytes { raw -> Int in
                let p = raw.bindMemory(to: Float.self)
                let base = p.count - vocab                         // last position
                var bi = 0, bv = -Float.infinity
                for j in 0..<vocab where p[base + j] > bv { bv = p[base + j]; bi = j }
                return bi
            }
            out.append(best)
            if best == 2 { break }
            next = Int64(best)
            for name in pastNames { if let v = result[name] { past[name] = v } }
        }
        let decodeMs = Date().timeIntervalSince(t1) * 1000
        let safe = out.map { $0 < tgtLimit ? $0 : 3 }
        let raw = tgtTokenizer.decode(safe)
        return Result(text: finish(raw), prefixed: preparedText,
                      sourceIds: ids, outputIds: out, encoderMs: encoderMs, decodeMs: decodeMs)
    }

    private func tensor(_ v: [Int64], shape: [Int]) throws -> ORTValue {
        let data = v.withUnsafeBufferPointer { NSMutableData(bytes: $0.baseAddress, length: $0.count * MemoryLayout<Int64>.size) }
        return try ORTValue(tensorData: data, elementType: .int64, shape: shape.map { NSNumber(value: $0) })
    }
}
