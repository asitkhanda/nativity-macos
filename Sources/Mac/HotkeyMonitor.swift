import AppKit
import CoreGraphics

/// Watches one modifier key from anywhere on the Mac with an event tap (it needs Input Monitoring). Modifier keys can be held alone
/// without typing anything, which is why they make good push-to-talk keys.
///
/// The tap lives on a thread of its own and answers in microseconds, whatever the app is doing. If it ran on the main thread, a moment
/// of heavy drawing would make macOS switch it off and keys would be lost or left half-handled. Only the key's own echo (the Globe
/// key's extra key press, which is what opens the emoji bar) is ever swallowed, and only when Accessibility is also allowed; every
/// modifier event passes through untouched. The decisions reach the main thread afterwards, stamped with when the key really moved.
@MainActor
final class HotkeyMonitor {
    var trigger: DictationTrigger = .fn { didSet { core.set(trigger: trigger) } }
    /// The recorded key combination, watched when `trigger` is `.custom`.
    var shortcut: CustomShortcut? { didSet { core.set(shortcut: shortcut) } }
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    /// Escape was pressed.
    var onEscape: (() -> Void)?
    /// A different key was pressed while the trigger is held, so it was part of a shortcut and not a dictation.
    var onChord: (() -> Void)?

    /// When the key event being handled really happened, in seconds. The app can be busy for a moment when a key arrives, so taps must
    /// be timed by this and not by when they were got round to.
    private(set) var eventTime: TimeInterval = 0
    /// The tap can swallow the Globe key's echo (Accessibility is allowed), not only listen.
    var swallowsFn: Bool { core.swallows }
    var isDown: Bool { core.down }
    var isRunning: Bool { thread != nil }

    private let core = TapCore()
    private var thread: TapThread?

    init() {
        core.deliver = { [weak self] event, time in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.dispatch(event, time) } }
        }
    }

    /// Starts watching. False when macOS has not allowed it yet.
    @discardableResult
    func start() -> Bool {
        guard thread == nil else { return true }
        guard CGPreflightListenEventAccess() else { return false }
        core.set(trigger: trigger)
        core.set(shortcut: shortcut)
        let t = TapThread(core: core)
        guard t.start(waitingUpTo: 2) else { return false }
        thread = t
        return true
    }

    func stop() {
        thread?.stop()
        thread = nil
        core.reset()
    }

    /// Tries to listen once even without permission. macOS lists an app under Input Monitoring only after it has tried.
    static func register() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let cb: CGEventTapCallBack = { _, _, event, _ in Unmanaged.passUnretained(event) }
        if let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: cb, userInfo: nil) {
            CFMachPortInvalidate(tap)
        }
    }

    private func dispatch(_ event: TapCore.Event, _ time: TimeInterval) {
        eventTime = time
        switch event {
        case .down: onDown?()
        case .up: onUp?()
        case .escape: onEscape?()
        case .chord: onChord?()
        }
    }
}

/// The part of the monitor the tap thread uses. Everything here is touched only under its lock or from the tap thread.
final class TapCore: @unchecked Sendable {
    enum Event { case down, up, escape, chord }

    private let lock = NSLock()
    private var _trigger: DictationTrigger = .fn
    private var _shortcut: CustomShortcut?
    private var _down = false
    private var _swallows = false
    private var keyHeld = false            // tap thread only: the shortcut's key went down and was taken
    private var sawFnFlag = false          // tap thread only
    var tap: CFMachPort?                    // tap thread only
    var deliver: ((Event, TimeInterval) -> Void)?

    /// The Globe key's own key code on keyboards that have one.
    private static let globeKeyCode: Int64 = 179

    var down: Bool { lock.lock(); defer { lock.unlock() }; return _down }
    var swallows: Bool { get { lock.lock(); defer { lock.unlock() }; return _swallows } set { lock.lock(); _swallows = newValue; lock.unlock() } }
    func set(trigger: DictationTrigger) { lock.lock(); _trigger = trigger; lock.unlock() }
    func set(shortcut: CustomShortcut?) { lock.lock(); _shortcut = shortcut; lock.unlock() }
    private var shortcut: CustomShortcut? { lock.lock(); defer { lock.unlock() }; return _shortcut }
    func reset() { lock.lock(); keyHeld = false; _down = false; _swallows = false; sawFnFlag = false; lock.unlock() }
    private var trigger: DictationTrigger { lock.lock(); defer { lock.unlock() }; return _trigger }

    private func setDown(_ value: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard value != _down else { return false }
        _down = value
        return true
    }

    /// A recorded combination: down when its key is pressed with exactly its modifiers, up when the key or any of those modifiers is let go.
    /// Its key presses are taken (when Accessibility allows) so the app in front never sees them.
    private func handleShortcut(type: CGEventType, keyCode: Int64, flags: CGEventFlags, autorepeat: Bool, seconds: Double) -> Bool {
        guard let sc = shortcut else { return false }
        let held = CustomShortcut.mask(flags)
        switch type {
        case .keyDown:
            if keyCode == Int64(sc.keyCode), held == sc.modifiers {
                keyHeld = swallows
                if !autorepeat, setDown(true) { deliver?(.down, seconds) }
                return swallows
            }
            if keyCode == 53 { deliver?(.escape, seconds) }
        case .keyUp:
            if keyCode == Int64(sc.keyCode) {
                if setDown(false) { deliver?(.up, seconds) }
                // The press was taken, so its release is too; otherwise the app would see a key come up that never went down.
                let taken = keyHeld
                keyHeld = false
                return taken
            }
        case .flagsChanged:
            if down, held & sc.modifiers != sc.modifiers, setDown(false) { deliver?(.up, seconds) }
        default: break
        }
        return false
    }

    /// Runs on the tap thread for every key event. Returns true to swallow it.
    func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags, time: CGEventTimestamp, autorepeat: Bool = false) -> Bool {
        let seconds = Double(time) / 1_000_000_000
        let trigger = self.trigger
        if trigger == .custom, type != .tapDisabledByTimeout, type != .tapDisabledByUserInput {
            return handleShortcut(type: type, keyCode: keyCode, flags: flags, autorepeat: autorepeat, seconds: seconds)
        }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            guard keyCode == trigger.keyCode else { return false }
            if trigger == .fn { sawFnFlag = true }
            let pressed: Bool
            switch trigger {
            case .fn: pressed = flags.contains(.maskSecondaryFn)
            case .rightOption, .leftOption: pressed = flags.contains(.maskAlternate)
            case .rightCommand: pressed = flags.contains(.maskCommand)
            case .rightControl, .leftControl: pressed = flags.contains(.maskControl)
            case .custom: pressed = false
            }
            if setDown(pressed) { deliver?(pressed ? .down : .up, seconds) }
        case .keyDown, .keyUp:
            // On keyboards with a Globe key, the key also sends an ordinary key press (code 179) when it is let go. That is what opens
            // the emoji bar, so it is swallowed, but it is an echo and must not count as another press. Only a keyboard that sends nothing
            // else (no modifier event) is driven by it.
            if keyCode == Self.globeKeyCode, trigger == .fn {
                if !sawFnFlag {
                    let pressed = type == .keyDown
                    if setDown(pressed) { deliver?(pressed ? .down : .up, seconds) }
                }
                return swallows
            }
            if type == .keyDown {
                if keyCode == 53 { deliver?(.escape, seconds) } else if down { deliver?(.chord, seconds) }
            }
        default: break
        }
        return false
    }
}

/// A thread that owns the event tap and its run loop.
private final class TapThread: Thread, @unchecked Sendable {
    private let core: TapCore
    private let ready = DispatchSemaphore(value: 0)
    private var runLoop: CFRunLoop?
    private var created = false

    init(core: TapCore) {
        self.core = core
        super.init()
        name = "space.asit.nativity.hotkey"
        qualityOfService = .userInteractive
    }

    func start(waitingUpTo seconds: Double) -> Bool {
        start()
        _ = ready.wait(timeout: .now() + seconds)
        return created
    }

    func stop() {
        if let tap = core.tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        core.tap = nil
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    override func main() {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let core = Unmanaged<TapCore>.fromOpaque(refcon).takeUnretainedValue()
            let swallow = core.handle(type: type, keyCode: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags, time: event.timestamp,
                                      autorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        let info = Unmanaged.passUnretained(core).toOpaque()
        var made: CFMachPort?
        if AXIsProcessTrusted() {
            made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: info)
            core.swallows = made != nil
        }
        if made == nil {
            made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: callback, userInfo: info)
            core.swallows = false
        }
        guard let tap = made else { ready.signal(); return }
        core.tap = tap
        created = true
        runLoop = CFRunLoopGetCurrent()
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        ready.signal()
        CFRunLoopRun()
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
    }
}
