import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// Types text into whichever app is in front: it puts the text on the clipboard, presses Command-V for you, and puts the old
/// clipboard back. That is the one method that works in every app, the way Wispr Flow and similar tools do it. Typing the
/// characters one at a time would be slow and breaks on Indian scripts.
@MainActor
enum TextInserter {
    enum Outcome: Equatable {
        case typed
        /// Left on the clipboard instead, with the reason, because typing was not possible.
        case copied(String)
        case refused(String)
    }

    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static var pendingSaved: [NSPasteboardItem] = []
    private static var hasPendingRestore = false
    private static var restoreTask: Task<Void, Never>?

    static func insert(_ text: String, restoreClipboard: Bool, pressReturn: Bool) async -> Outcome {
        guard AXIsProcessTrusted() else {
            Platform.copy(text)
            return .copied("Copied. Allow Accessibility to type it for you.")
        }
        // Browsers and some apps turn on "secure input" while a password box has the cursor, even when the box cannot be seen as one.
        if IsSecureEventInputEnabled() || focusedElementIsPassword() { return .refused("Not typed into a password field.") }

        let board = NSPasteboard.general
        restoreTask?.cancel()
        let saved: [NSPasteboardItem]
        if restoreClipboard {
            if hasPendingRestore {
                saved = pendingSaved
            } else {
                saved = snapshot(board)
                pendingSaved = saved
                hasPendingRestore = true
            }
        } else {
            saved = []
            pendingSaved = []
            hasPendingRestore = false
        }
        board.clearContents()
        board.setString(text, forType: .string)
        // Tells clipboard managers not to keep this one.
        board.setData(Data(), forType: concealed)
        board.setData(Data(), forType: transient)
        let ours = board.changeCount

        post(key: pasteKeyCode(), flags: .maskCommand)
        if pressReturn {
            try? await Task.sleep(for: .milliseconds(60))
            post(key: CGKeyCode(kVK_Return), flags: [])
        }
        if restoreClipboard {
            // Restore the user's prior clipboard asynchronously so feedback sound and pill update without blocking for 450 ms.
            restoreTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                if board.changeCount == ours {
                    board.clearContents()
                    if !saved.isEmpty { board.writeObjects(saved) }
                }
                pendingSaved = []
                hasPendingRestore = false
            }
        }
        return .typed
    }

    // MARK: Pieces

    private static func snapshot(_ board: NSPasteboard) -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }

    private static func post(key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    /// The key code that makes "v" on the keyboard layout in use, so Command-V is right on Dvorak, AZERTY and the rest.
    private static func pasteKeyCode() -> CGKeyCode {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return CGKeyCode(kVK_ANSI_V) }
        let data = unsafeBitCast(raw, to: CFData.self)
        guard let bytes = CFDataGetBytePtr(data) else { return CGKeyCode(kVK_ANSI_V) }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        for code in 0..<128 {
            var dead: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
            if status == noErr, length == 1, chars[0] == UniChar(UInt8(ascii: "v")) { return CGKeyCode(code) }
        }
        return CGKeyCode(kVK_ANSI_V)
    }

    /// Whether the text field that has the cursor is a password field.
    private static func focusedElementIsPassword() -> Bool {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success, let focused else { return false }
        guard CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let element = focused as! AXUIElement  // checked just above
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        return (subrole as? String) == "AXSecureTextField"
    }
}
