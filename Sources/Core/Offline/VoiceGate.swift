import Foundation

/// Tells speech from the quiet of a room, from the loudness of 100 ms chunks.
///
/// It learns how loud the room is when nobody is talking: quickly downwards (a quieter room is believed at once), slowly upwards
/// (so a long, loud stretch of speech cannot drag the room level up and shut the gate on the speaker). Speech has to be clearly
/// above that level to start, and has to fall back near it to count as a pause.
struct VoiceGate {
    private(set) var floor: Float = 0.004

    /// Loudness that opens a phrase. The absolute minimum is low enough for a quiet or distant voice once `SpeechGain` has lifted it.
    var startLevel: Float { max(0.008, floor * 3) }
    /// Loudness below which a phrase is paused.
    var keepLevel: Float { max(0.005, floor * 1.8) }

    mutating func update(level: Float, inSpeech: Bool) {
        if level < floor {
            floor += (level - floor) * 0.1
        } else if level < startLevel {
            floor += (level - floor) * 0.05
        } else if inSpeech {
            floor += (level - floor) * 0.0005
        }
    }

    static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        var sum: Float = 0
        for v in x { sum += v * v }
        return (sum / Float(x.count)).squareRoot()
    }
}

/// Brings one voice source to a steady level before sources are mixed, so a quiet voice (someone far from the microphone, or the
/// other side of a call at low volume) is not lost under a loud one. Gain rises slowly while a voice is speaking and is held in
/// the gaps; it is not applied to quiet room sound, so the noise is never lifted along with the voice.
struct SpeechGain {
    private var gate = VoiceGate()
    private(set) var gain: Float = 1
    static let target: Float = 0.06
    static let range: ClosedRange<Float> = 0.4...8

    /// Returns the samples with the gain applied. `x` is -1...1.
    mutating func apply(_ x: [Float]) -> [Float] {
        let level = VoiceGate.rms(x)
        let voiced = level >= gate.startLevel
        gate.update(level: level, inSpeech: voiced)
        guard voiced else { return x }
        let wanted = min(Self.range.upperBound, max(Self.range.lowerBound, Self.target / max(level, 0.0001)))
        // Turn down fast (a sudden loud sound), turn up slowly.
        gain += (wanted - gain) * (wanted < gain ? 0.5 : 0.1)
        return x.map { $0 * gain }
    }
}

/// The microphone and the Mac's sound, blended into the one stream the speech model reads.
///
/// Each source is levelled, then summed, and everything that has arrived is passed on every time: the blend never waits for the
/// other source and never throws audio away to keep the two in step. (The earlier version handed on one 100 ms block per 100 ms
/// and dropped the oldest audio past half a second, so any pause in the app lost words for good.)
struct AudioMixer {
    static let block = 1600
    /// A source that has fallen this far behind is a fault, not a delay; only then is the oldest audio dropped.
    static let ceiling = 16000 * 10
    private var mic: [Int16] = []
    private var system: [Int16] = []
    private var micGain = SpeechGain()
    private var systemGain = SpeechGain()
    private(set) var dropped = 0

    mutating func addMicrophone(_ s: [Int16]) { mic.append(contentsOf: s); dropped += Self.limit(&mic) }
    mutating func addSystem(_ s: [Int16]) { system.append(contentsOf: s); dropped += Self.limit(&system) }

    /// Drops the oldest audio past the ceiling and says how much.
    private static func limit(_ buffer: inout [Int16]) -> Int {
        let extra = buffer.count - ceiling
        guard extra > 0 else { return 0 }
        buffer.removeFirst(extra)
        return extra
    }

    /// Every complete 100 ms block that is ready. With `flush`, whatever is left too, even if shorter.
    mutating func drain(flush: Bool = false) -> [[Int16]] {
        var out: [[Int16]] = []
        while max(mic.count, system.count) >= Self.block { out.append(mixBlock(Self.block)) }
        if flush, max(mic.count, system.count) > 0 { out.append(mixBlock(max(mic.count, system.count))) }
        return out
    }

    private mutating func mixBlock(_ n: Int) -> [Int16] {
        let m = Array(mic.prefix(n)), s = Array(system.prefix(n))
        mic.removeFirst(m.count); system.removeFirst(s.count)
        let a = micGain.apply(m.map { Float($0) / 32768 })
        let b = systemGain.apply(s.map { Float($0) / 32768 })
        var out = [Int16](repeating: 0, count: n)
        for i in 0..<n {
            let v = (i < a.count ? a[i] : 0) + (i < b.count ? b[i] : 0)
            out[i] = Int16(max(-32767, min(32767, Self.soften(v) * 32768)))
        }
        return out
    }

    /// Rounds off peaks above 0.8 instead of cutting them flat.
    private static func soften(_ v: Float) -> Float {
        let a = abs(v)
        guard a > 0.8 else { return v }
        let s = 0.8 + 0.2 * tanhf((a - 0.8) / 0.2)
        return v < 0 ? -s : s
    }
}
