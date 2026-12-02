import AppKit
import Carbon.HIToolbox

/// Decides whether a recorded key combination is safe to use as the dictation key: one that does not collide with what macOS or
/// ordinary typing already does with it. The key is swallowed while it is held, so a combination that something else needs would break
/// that something else.
enum ShortcutRules {
    private static let command = CustomShortcut.command
    private static let option = CustomShortcut.option
    private static let control = CustomShortcut.control
    private static let shift = CustomShortcut.shift

    /// F1 to F20, by key code. The key's name is shown in the recorder and the rules below.
    static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    private static let highFunctionKeys: Set<UInt16> = [105, 107, 113, 106, 64, 79, 80, 90]

    /// Names for keys that have no letter to show.
    private static let keyNames: [UInt16: String] = [
        49: "Space", 36: "Return", 76: "Enter", 48: "Tab", 51: "Delete", 117: "Forward Delete", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "Home", 119: "End", 116: "Page Up", 121: "Page Down", 114: "Help",
    ]

    /// The name to show for a key.
    static func name(keyCode: UInt16, characters: String?) -> String {
        if let f = functionKeys[keyCode] { return f }
        if let n = keyNames[keyCode] { return n }
        if let c = characters?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty { return c.uppercased() }
        return "Key \(keyCode)"
    }

    /// Why the combination cannot be used, in one plain sentence, or nil when it is fine.
    static func problem(for s: CustomShortcut) -> String? {
        let m = s.modifiers & CustomShortcut.all
        let held = [command, option, control].filter { m & $0 != 0 }.count

        if s.keyCode == 53 { return "Escape cancels a dictation, so it cannot start one." }
        // Keys that edit or move around text in every app.
        if [48, 36, 76, 51, 117].contains(s.keyCode) {
            return "\(s.key) is used for typing and moving around in every app. Choose another key."
        }

        if functionKeys[s.keyCode] != nil {
            // Without fn, F1 to F12 on a Mac laptop are brightness, volume and the like. F13 to F20 have no job of their own.
            if m == 0, !highFunctionKeys.contains(s.keyCode) {
                return "\(s.key) on its own controls the Mac (brightness, volume and so on). Hold Control or Option with it, or use F13 to F20."
            }
        } else if held < 2 {
            // One modifier is what every app's own shortcuts and typed characters (Option-E, Control-A) are made of.
            return "Use at least two of Control, Option and Command together, such as ⌃⌥D. Single-modifier shortcuts belong to apps and to typing."
        }

        if systemShortcuts().contains(where: { $0.code == s.keyCode && $0.modifiers == m }) || builtIn.contains(where: { $0.code == s.keyCode && $0.modifiers == m }) {
            return "\(s.label) is already a macOS shortcut. Choose another, or turn that one off in System Settings, Keyboard, Keyboard Shortcuts."
        }
        return nil
    }

    private struct Combo: Hashable { let code: UInt16; let modifiers: UInt }

    /// A few macOS shortcuts that are not in the list the system reports.
    private static let builtIn: [Combo] = [
        Combo(code: 2, modifiers: command | option),            // ⌥⌘D  show or hide the Dock
        Combo(code: 4, modifiers: command | option),            // ⌥⌘H  hide others
        Combo(code: 46, modifiers: command | option),           // ⌥⌘M  minimise all
        Combo(code: 13, modifiers: command | option),           // ⌥⌘W  close all
        Combo(code: 12, modifiers: command | control),          // ⌃⌘Q  lock screen
        Combo(code: 49, modifiers: command | control),          // ⌃⌘Space  emoji and symbols
        Combo(code: 3, modifiers: command | control),           // ⌃⌘F  full screen
        Combo(code: 2, modifiers: command | control),           // ⌃⌘D  look up
    ]

    /// The shortcuts macOS has switched on (Spotlight, Mission Control, screenshots, input sources and the rest), read from the system.
    private static func systemShortcuts() -> [Combo] {
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr, let list = raw?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard (entry[kHISymbolicHotKeyEnabled as String] as? NSNumber)?.boolValue == true,
                  let code = (entry[kHISymbolicHotKeyCode as String] as? NSNumber)?.intValue, code >= 0, code < 0xFFFF,
                  let mods = (entry[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uintValue else { return nil }
            return Combo(code: UInt16(code), modifiers: mods & CustomShortcut.all)
        }
    }
}
