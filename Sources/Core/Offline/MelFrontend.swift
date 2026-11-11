import Accelerate
import Foundation

/// Turns 16 kHz mono audio into the 80-band log-mel features the Conformer models expect.
///
/// This reproduces NeMo's `AudioToMelSpectrogramPreprocessor` as the models were exported with it: pre-emphasis 0.97, a
/// 400-sample Hann window in a 512-point FFT with a 160-sample hop (reflect-padded by 256 on each side), power spectrum,
/// the shipped mel filterbank, a natural log with a tiny guard, then per-band mean and standard deviation normalisation.
final class MelFrontend {
    static let nFFT = 512
    static let hop = 160
    static let bands = 80
    static let bins = 257
    private static let windowLength = 400
    private static let pad = 256

    private let window512: [Float]
    private let melFilters: [Float]  // 257 x 80, row-major
    private let fftSetup: FFTSetup

    /// The blob holds the 400 window values followed by the 257 x 80 filterbank, as little-endian float32.
    init?(blob: Data) {
        let floats = blob.count / MemoryLayout<Float>.size
        guard floats == Self.windowLength + Self.bins * Self.bands else { return nil }
        let all: [Float] = blob.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        var w = [Float](repeating: 0, count: Self.nFFT)
        // The 400-sample window sits in the middle of the 512-point frame, as torch.stft centres it.
        let offset = (Self.nFFT - Self.windowLength) / 2
        for i in 0..<Self.windowLength { w[offset + i] = all[i] }
        window512 = w
        melFilters = Array(all[Self.windowLength...])
        guard let setup = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)) else { return nil }
        fftSetup = setup
    }

    deinit { vDSP_destroy_fftsetup(fftSetup) }

    /// Returns the features as 80 rows of `frames` values each, plus the frame count. Needs a little over 256 samples.
    func features(_ pcm: [Float]) -> (data: [Float], frames: Int)? {
        let length = pcm.count
        guard length > Self.pad + 1 else { return nil }
        let frames = length / Self.hop + 1

        // Pre-emphasis, then reflect padding so the first and last frames are centred on the audio's ends.
        var emphasised = [Float](repeating: 0, count: length)
        emphasised[0] = pcm[0]
        for i in 1..<length { emphasised[i] = pcm[i] - 0.97 * pcm[i - 1] }
        var padded = [Float](repeating: 0, count: length + 2 * Self.pad)
        for i in 0..<length { padded[Self.pad + i] = emphasised[i] }
        for j in 0..<Self.pad {
            padded[j] = emphasised[Self.pad - j]
            padded[Self.pad + length + j] = emphasised[length - 2 - j]
        }

        // Power spectrum of every frame.
        var power = [Float](repeating: 0, count: frames * Self.bins)
        var frame = [Float](repeating: 0, count: Self.nFFT)
        var real = [Float](repeating: 0, count: Self.nFFT / 2)
        var imag = [Float](repeating: 0, count: Self.nFFT / 2)
        for f in 0..<frames {
            let start = f * Self.hop
            vDSP_vmul(Array(padded[start..<start + Self.nFFT]), 1, window512, 1, &frame, 1, vDSP_Length(Self.nFFT))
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

        // Mel filterbank: (frames x 257) times (257 x 80), then the log.
        var mel = [Float](repeating: 0, count: frames * Self.bands)
        vDSP_mmul(power, 1, melFilters, 1, &mel, 1, vDSP_Length(frames), vDSP_Length(Self.bands), vDSP_Length(Self.bins))
        var guardValue: Float = 5.960464477539063e-08
        vDSP_vsadd(mel, 1, &guardValue, &mel, 1, vDSP_Length(mel.count))
        var count = Int32(mel.count)
        vvlogf(&mel, mel, &count)

        // Transpose to bands x frames and normalise each band over time (unbiased standard deviation).
        var out = [Float](repeating: 0, count: Self.bands * frames)
        let n = Float(frames)
        for b in 0..<Self.bands {
            var mean: Float = 0
            for t in 0..<frames { mean += mel[t * Self.bands + b] }
            mean /= n
            var sq: Float = 0
            for t in 0..<frames { let d = mel[t * Self.bands + b] - mean; sq += d * d }
            let std = max(sq / max(n - 1, 1), 5.9604644775390625e-08).squareRoot()
            let inv = 1 / (std + 1e-5)
            for t in 0..<frames { out[b * frames + t] = (mel[t * Self.bands + b] - mean) * inv }
        }
        return (out, frames)
    }
}
