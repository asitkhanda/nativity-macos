import Accelerate
import Foundation
import OnnxRuntimeBindings

/// The 128-band log-mel features SraVaani expects. They are made the way its own ONNX script makes them, with librosa: no
/// pre-emphasis, a 400-sample Hann window in a 512-point FFT, a 160-sample hop, no padding, the power spectrum, the Slaney mel
/// filterbank, a natural log, then each band normalised over time (population standard deviation).
final class VaaniMel {
    static let nFFT = 512
    static let hop = 160
    static let bands = 128
    static let bins = 257
    private static let windowLength = 400

    private let window512: [Float]
    private let melFilters: [Float]  // 257 x 128, row-major
    private let fftSetup: FFTSetup

    /// The blob holds the 400 window values followed by the 257 x 128 filterbank, as little-endian float32.
    init?(blob: Data) {
        let floats = blob.count / MemoryLayout<Float>.size
        guard floats == Self.windowLength + Self.bins * Self.bands else { return nil }
        let all: [Float] = blob.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        var w = [Float](repeating: 0, count: Self.nFFT)
        let offset = (Self.nFFT - Self.windowLength) / 2
        for i in 0..<Self.windowLength { w[offset + i] = all[i] }
        window512 = w
        melFilters = Array(all[Self.windowLength...])
        guard let setup = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)) else { return nil }
        fftSetup = setup
    }

    deinit { vDSP_destroy_fftsetup(fftSetup) }

    /// Returns 128 rows of `frames` values each, plus the frame count. Needs at least one 512-sample frame.
    func features(_ pcm: [Float]) -> (data: [Float], frames: Int)? {
        guard pcm.count >= Self.nFFT else { return nil }
        let frames = 1 + (pcm.count - Self.nFFT) / Self.hop
        var power = [Float](repeating: 0, count: frames * Self.bins)
        var frame = [Float](repeating: 0, count: Self.nFFT)
        var real = [Float](repeating: 0, count: Self.nFFT / 2)
        var imag = [Float](repeating: 0, count: Self.nFFT / 2)
        for f in 0..<frames {
            let start = f * Self.hop
            vDSP_vmul(Array(pcm[start..<start + Self.nFFT]), 1, window512, 1, &frame, 1, vDSP_Length(Self.nFFT))
            real.withUnsafeMutableBufferPointer { rp in
                imag.withUnsafeMutableBufferPointer { ip in
                    var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                    frame.withUnsafeBytes { raw in
                        vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(Self.nFFT / 2))
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, 9, FFTDirection(FFT_FORWARD))
                }
            }
            // vDSP returns twice the true transform, with the Nyquist term packed into the first imaginary slot.
            let base = f * Self.bins
            power[base] = (real[0] * real[0]) / 4
            power[base + 256] = (imag[0] * imag[0]) / 4
            for k in 1..<256 { power[base + k] = (real[k] * real[k] + imag[k] * imag[k]) / 4 }
        }
        var mel = [Float](repeating: 0, count: frames * Self.bands)
        vDSP_mmul(power, 1, melFilters, 1, &mel, 1, vDSP_Length(frames), vDSP_Length(Self.bands), vDSP_Length(Self.bins))
        var guardValue: Float = 5.960464477539063e-08   // 2^-24
        vDSP_vsadd(mel, 1, &guardValue, &mel, 1, vDSP_Length(mel.count))
        var count = Int32(mel.count)
        vvlogf(&mel, mel, &count)
        var out = [Float](repeating: 0, count: Self.bands * frames)
        let n = Float(frames)
        for b in 0..<Self.bands {
            var mean: Float = 0
            for t in 0..<frames { mean += mel[t * Self.bands + b] }
            mean /= n
            var sq: Float = 0
            for t in 0..<frames { let d = mel[t * Self.bands + b] - mean; sq += d * d }
            let inv = 1 / ((sq / n).squareRoot() + 1e-5)
            for t in 0..<frames { out[b * frames + t] = (mel[t * Self.bands + b] - mean) * inv }
        }
        return (out, frames)
    }
}

/// SraVaani: an encoder and a CTC head, shared by every language. No language is given; the model works out what is being said.
final class VaaniDecoder: SpeechDecoder {
    private let encoder: ORTSession
    private let ctc: ORTSession
    private let frontend: VaaniMel
    private let tokens: [String]

    init(directory: URL, threads: Int) throws {
        func path(_ name: String) throws -> String {
            let p = directory.appendingPathComponent(name).path
            guard FileManager.default.fileExists(atPath: p) else { throw OfflineError.missingFile(name) }
            return p
        }
        guard let blob = try? Data(contentsOf: URL(fileURLWithPath: try path("mel128.bin"))), let mel = VaaniMel(blob: blob) else {
            throw OfflineError.missingFile("mel128.bin")
        }
        frontend = mel
        // Each line is "token id"; the last id is the CTC blank.
        guard let vocabText = try? String(contentsOfFile: try path("vocab.txt"), encoding: .utf8) else { throw OfflineError.missingFile("vocab.txt") }
        var byId: [Int: String] = [:]
        for line in vocabText.split(separator: "\n") {
            guard let space = line.lastIndex(of: " "), let id = Int(line[line.index(after: space)...]) else { continue }
            byId[id] = String(line[..<space])
        }
        guard let last = byId.keys.max() else { throw OfflineError.missingFile("vocab.txt") }
        tokens = (0...last).map { byId[$0] ?? "" }
        let options = try OnnxEnvironment.options(threads: threads)
        encoder = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("encoder.int8.onnx"), sessionOptions: options)
        ctc = try ORTSession(env: OnnxEnvironment.shared, modelPath: try path("ctc.onnx"), sessionOptions: options)
    }

    func words(_ pcm: [Float], language: String) throws -> [TimedWord] {
        guard let (feats, frames) = frontend.features(pcm) else { throw OfflineError.audioTooShort }
        let encoded = try encoder.run(
            withInputs: ["audio_signal": try tensor(feats, shape: [1, VaaniMel.bands, frames]), "length": try lengthTensor(Int64(frames))],
            outputNames: ["outputs"], runOptions: nil)
        guard let hidden = encoded["outputs"] else { throw OfflineError.badOutput("no encoder output") }
        let scored = try ctc.run(withInputs: ["encoder_output": hidden], outputNames: ["logprobs"], runOptions: nil)
        guard let scores = scored["logprobs"] else { throw OfflineError.badOutput("no scores") }
        let shape = try scores.tensorTypeAndShapeInfo().shape.map { $0.intValue }
        guard shape.count == 3, shape[2] == tokens.count else { throw OfflineError.badOutput("shape \(shape)") }
        let data = try scores.tensorData() as Data
        let rows = shape[1], width = shape[2]
        let best: [Int] = data.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: Float.self).baseAddress!
            return (0..<rows).map { r in
                var value: Float = 0
                var index: vDSP_Length = 0
                vDSP_maxvi(p + r * width, 1, &value, &index, vDSP_Length(width))
                return Int(index)
            }
        }
        return collapseCTC(best, blank: tokens.count - 1, tokens: tokens, secondsPerFrame: Double(pcm.count) / 16000 / Double(max(1, rows)))
    }

    private func tensor(_ values: [Float], shape: [Int]) throws -> ORTValue {
        let data = values.withUnsafeBufferPointer { NSMutableData(bytes: $0.baseAddress, length: $0.count * MemoryLayout<Float>.size) }
        return try ORTValue(tensorData: data, elementType: .float, shape: shape.map { NSNumber(value: $0) })
    }

    private func lengthTensor(_ value: Int64) throws -> ORTValue {
        var v = value
        let data = NSMutableData(bytes: &v, length: MemoryLayout<Int64>.size)
        return try ORTValue(tensorData: data, elementType: .int64, shape: [1])
    }
}
