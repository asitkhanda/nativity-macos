import Foundation

/// Easing and staging helpers, matching the design's timeline. `p` runs 0 (ready) to 1 (listening) across `timeline` seconds,
/// and each part of the animation takes its own slice of it.
enum Motion {
    /// The length the stages are laid out against, in design seconds.
    static let span = 0.9
    /// How long the whole transition actually takes, in seconds.
    #if DEBUG
    // `-slow` stretches the mic's transition to six seconds, for checking its stages one by one.
    static let timeline = CommandLine.arguments.contains("-slow") ? 6.0 : 1.3
    #else
    static let timeline = 1.3
    #endif

    static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
    static func inOut2(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
    static func inOut3(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    static func out2(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
    static func ss(_ p: Double, _ a: Double, _ b: Double) -> Double {
        let x = clamp01((p - a) / (b - a))
        return x * x * (3 - 2 * x)
    }
    /// Progress 0 to 1 of a step that starts `start` seconds into the timeline and lasts `dur` seconds.
    static func at(_ p: Double, _ start: Double, _ dur: Double) -> Double { clamp01((p * span - start) / dur) }
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
}

/// Smooths the microphone level a frame at a time: quick to rise with the voice, slower to fall.
/// It is a reference type so the drawing code can advance it without triggering view updates.
final class LevelFollower {
    private(set) var value = 0.0
    private var last = 0.0

    func step(target: Double, now: Double) -> Double {
        if now == last { return value }
        let dt = min(0.05, max(0.001, now - last))
        last = now
        let k = 1 - exp(-dt * (target > value ? 16 : 4.5))
        value += (target - value) * k
        return value
    }
}
