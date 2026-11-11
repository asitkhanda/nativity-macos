import Accelerate
import Foundation

/// Finds the pitch of a short stretch of 16 kHz speech, using the normalised square difference (McLeod's method):
/// a voiced sound repeats itself, so the signal matches a copy of itself shifted by one period.
struct PitchDetector {
    static let sampleRate = 16000.0
    static let window = 768
    private static let minLag = 46   // about 350 Hz
    private static let maxLag = 200  // 80 Hz

    /// The pitch in Hz, or nil when the sound is not clearly voiced (silence, breath, hiss, consonants).
    static func hz(_ x: [Float]) -> Double? {
        guard x.count >= window else { return nil }
        let s = Array(x.suffix(window))
        // Every lag tried, up to maxLag + 1, must stay inside the window, so the compared stretch is that much shorter.
        let n = window - (maxLag + 1)
        var energy: Float = 0
        vDSP_svesq(s, 1, &energy, vDSP_Length(window))
        // Too quiet to hold a pitch.
        guard energy / Float(window) > 1e-6 else { return nil }

        // Running sums of squares, so the energy at each lag is two lookups.
        var cum = [Float](repeating: 0, count: window + 1)
        for i in 0..<window { cum[i + 1] = cum[i] + s[i] * s[i] }

        var nsdf = [Float](repeating: 0, count: maxLag + 2)
        s.withUnsafeBufferPointer { p in
            for lag in minLag - 1...maxLag + 1 {
                var m: Float = 0
                vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &m, vDSP_Length(n))
                let e = cum[n] + (cum[n + lag] - cum[lag])
                nsdf[lag] = e > 0 ? 2 * m / e : 0
            }
        }

        // The first clear peak, not the tallest, so a pitch is not mistaken for its octave below.
        var best: Float = 0
        for lag in minLag...maxLag where nsdf[lag] > nsdf[lag - 1] && nsdf[lag] >= nsdf[lag + 1] { best = max(best, nsdf[lag]) }
        guard best > 0.6 else { return nil }
        for lag in minLag...maxLag where nsdf[lag] > nsdf[lag - 1] && nsdf[lag] >= nsdf[lag + 1] && nsdf[lag] >= 0.88 * best {
            // Parabola through the peak and its neighbours, for a fraction of a sample.
            let a = nsdf[lag - 1], b = nsdf[lag], c = nsdf[lag + 1]
            let d = a - 2 * b + c
            let shift = d == 0 ? 0 : Double(0.5 * (a - c) / d)
            return sampleRate / (Double(lag) + max(-1, min(1, shift)))
        }
        return nil
    }
}

/// The recent history of the voice: how loud it was, and how high or low it was against the speaker's own usual pitch.
/// The glow's edge draws this as a wave that scrolls by. It is a reference type written from the audio callback and read
/// every frame by the drawing code, both on the main thread, so it does not trigger view updates.
final class VoiceTrace {
    struct Sample { var t: Double; var pitch: Double; var energy: Double }

    /// Seconds of history that fit across the edge.
    static let span = 3.0

    private let lock = NSLock()
    private var samples: [Sample] = []
    private var center: Double?
    private var pitch = 0.0
    private var energy = 0.0
    private var lastSimulated = 0.0

    /// Adds a reading. `level` is 0 to 1; `hz` is nil when there is no clear pitch.
    func push(level: Double, hz: Double?, at t: Double) {
        lock.lock(); defer { lock.unlock() }
        // Loudness rises quickly and falls gently, so a word reads as one swell.
        energy += (level - energy) * (level > energy ? 0.7 : 0.18)
        if let hz, level > 0.08 {
            let st = 12 * log2(hz / 100)
            // The usual pitch is learned as the voice goes, slowly, so the wave shows movement around the speaker's own middle.
            center = center.map { $0 + (st - $0) * 0.015 } ?? st
            let rel = max(-1, min(1, (st - (center ?? st)) / 4))
            pitch += (rel - pitch) * 0.55
        } else {
            // No pitch to follow (a pause, a consonant): settle back to the middle.
            pitch *= 0.88
        }
        samples.append(Sample(t: t, pitch: pitch, energy: energy))
        let cutoff = t - Self.span - 0.5
        if let i = samples.firstIndex(where: { $0.t >= cutoff }), i > 0 { samples.removeFirst(i) }
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        samples.removeAll()
        center = nil
        pitch = 0
        energy = 0
    }

    /// The reading `age` seconds ago, as of time `now`.
    func reading(age: Double, now: Double) -> (pitch: Double, energy: Double) {
        lock.lock(); defer { lock.unlock() }
        let t = now - age
        guard let first = samples.first, let last = samples.last else { return (0, 0) }
        if t <= first.t { return (first.pitch, first.energy) }
        if t >= last.t { return (last.pitch, last.energy) }
        var lo = 0, hi = samples.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if samples[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = samples[lo], b = samples[hi]
        let k = (t - a.t) / max(1e-6, b.t - a.t)
        return (a.pitch + (b.pitch - a.pitch) * k, a.energy + (b.energy - a.energy) * k)
    }

    #if DEBUG
    /// Debug only: a made-up voice that rises and falls like speech, to check the visuals without a microphone.
    func simulate(at t: Double) {
        guard t - lastSimulated >= 0.04 else { return }
        lastSimulated = t
        let phrase = pow(max(0, sin(t * 0.9)) * max(0, sin(t * 0.37 + 1)), 0.5)
        let syl = 0.5 + 0.5 * sin(t * 7)
        let level = min(1, 0.1 + phrase * (0.3 + 0.7 * syl * syl))
        // A rising-falling contour inside each phrase, like a question or a stressed word.
        let st = 3.5 * sin(t * 2.3) + 2 * sin(t * 5.1 + 1)
        push(level: level, hz: level > 0.2 ? 130 * pow(2, st / 12) : nil, at: t)
    }
    #endif
}
