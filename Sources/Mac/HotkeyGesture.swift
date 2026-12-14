import Foundation

/// What the dictation key means, as a plain state machine with no timers, windows or microphone: it is told when the key goes down and
/// up (with the event's own time) and what stage the dictation is in, and answers with what to do. `DictationController` carries the
/// answer out. Keeping it apart is what lets the tap, double-tap and hands-free rules be tested.
struct HotkeyGesture {
    /// Where the dictation is, as far as the key is concerned.
    enum Stage: Equatable {
        /// Nothing is being recorded: idle, or the last dictation is still being read, shown or has failed. A press starts a new one.
        case settled
        /// The recording is opening.
        case starting
        /// Recording while the key is held (or, in press-to-start mode, until the next press).
        case listening
        /// Hands-free: recording until the key is pressed again.
        case locked
    }

    enum Action: Equatable {
        case none
        /// Start recording; `locked` is true when it keeps going after the key is let go.
        case begin(locked: Bool)
        /// Stop recording and type what was said.
        case finish
        /// Stop, but only once the recording has finished opening.
        case requestFinish
        /// Throw the recording away.
        case cancel
        /// Switch to hands-free.
        case lock
        /// A quick tap was let go: start the tap window. When it runs out, call `tapWindowExpired()`.
        case armTapWindow
    }

    /// A press shorter than this is a tap, not a hold.
    static let tapSeconds = 0.35
    /// A second tap must start within this long of the first one's release.
    static let doubleTapSeconds = 0.3
    /// How long the tap window stays open: longer than the gap itself, because the app may be busy when the second press arrives and
    /// that press is judged by its own time.
    static var tapWindowSeconds: Double { doubleTapSeconds + 0.35 }
    /// A key that turns out to be part of a shortcut such as Command-C, this soon after it went down, throws the dictation away.
    static let chordSeconds = 0.5

    private(set) var pressedAt: TimeInterval = -1e9
    private(set) var releasedAt: TimeInterval = -1e9
    private(set) var tapPending = false
    private var ignoreNextUp = false
    private var lockWhenStarted = false

    /// The recording was started some other way (the menu), so the key's own press time means nothing.
    mutating func startedElsewhere() { pressedAt = -1e9 }

    /// A new recording is opening.
    mutating func began() { lockWhenStarted = false }

    /// True once if a second tap asked for hands-free while the recording was still opening; the controller then locks on starting.
    mutating func takeLockWhenStarted() -> Bool {
        defer { lockWhenStarted = false }
        return lockWhenStarted
    }

    /// The dictation was cancelled: forget a tap that was waiting for its second half.
    mutating func cancelled() { tapPending = false }

    mutating func keyDown(at time: TimeInterval, stage: Stage, mode: DictationMode) -> Action {
        switch stage {
        case .settled:
            // Also while the last dictation is still being read or shown: the next one starts at once.
            pressedAt = time
            return .begin(locked: mode == .toggle)
        case .locked:
            ignoreNextUp = true
            return .finish
        case .starting, .listening:
            if tapPending, time - releasedAt <= Self.doubleTapSeconds + 0.1 {
                // A second tap straight after a quick one: hands-free, until the key is pressed again (or the close button).
                tapPending = false
                ignoreNextUp = true
                if stage == .starting { lockWhenStarted = true; return .none }
                return .lock
            }
            // Pressed again before it had started: that is a tap to cancel.
            return stage == .starting ? .cancel : .none
        }
    }

    mutating func keyUp(at time: TimeInterval, stage: Stage, mode: DictationMode) -> Action {
        if ignoreNextUp { ignoreNextUp = false; return .none }
        guard mode == .hold, stage == .starting || stage == .listening else { return .none }
        releasedAt = time
        if time - pressedAt < Self.tapSeconds {
            // A quick tap. It only means something if a second one follows at once; otherwise it was an accident, and the recording is
            // thrown away without typing anything.
            tapPending = true
            return .armTapWindow
        }
        return .requestFinish
    }

    /// The tap window ran out with no second tap.
    mutating func tapWindowExpired() -> Action {
        guard tapPending else { return .none }
        tapPending = false
        return .cancel
    }

    /// The key turned out to be part of a shortcut such as Command-C.
    func chord(at time: TimeInterval, stage: Stage) -> Action {
        time - pressedAt < Self.chordSeconds && stage != .settled ? .cancel : .none
    }
}
