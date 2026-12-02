import AppKit
import SwiftUI

/// Records the person's own dictation key: press the combination, and it is checked against what macOS and typing already use.
/// A combination that clashes is refused with the reason, and the recorder keeps listening so another can be tried at once.
struct ShortcutRecorder: View {
    @Environment(AppSettings.self) private var settings
    @State private var recording = false
    @State private var held = ""
    @State private var problem: String?
    @State private var monitor: Any?

    var body: some View {
        let current = settings.dictation.shortcut
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(recording ? (held.isEmpty ? "Press your keys…" : held) : (current?.label ?? "Not set"))
                    .font(.nv(size: 17, weight: .semibold))
                    .foregroundStyle(recording ? Color.nvAccentText : (current == nil ? Color.nvMuted : Color.nvInk))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.nvControl, in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(recording ? Color.accent600.opacity(0.7) : Color.nvLine.opacity(0.7), lineWidth: recording ? 1.5 : 1))
                Button(recording ? "Cancel" : (current == nil ? "Record" : "Change")) { recording ? stop() : start() }
                    .buttonStyle(.glass(recording ? .secondary : .primary))
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.nv(size: 12)).foregroundStyle(Color.nvDangerText).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(recording ? "Hold the keys together, for example ⌃⌥D. Esc cancels." : "Pick keys that nothing else uses. Nativity checks them for you.")
                    .font(.nv(size: 12)).foregroundStyle(Color.nvMuted).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        problem = nil; held = ""; recording = true
        DictationController.shared.recordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event) ? nil : event
        }
    }

    private func stop() {
        recording = false; held = ""
        DictationController.shared.recordingShortcut = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns true when the event was used up (so the Mac does not beep at it).
    private func handle(_ event: NSEvent) -> Bool {
        let mods = UInt(event.modifierFlags.rawValue) & CustomShortcut.all
        if event.type == .flagsChanged { held = CustomShortcut.symbols(mods); return true }
        if event.keyCode == 53 { stop(); return true }
        let shortcut = CustomShortcut(keyCode: event.keyCode, modifiers: mods,
                                      key: ShortcutRules.name(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers))
        held = shortcut.label
        if let why = ShortcutRules.problem(for: shortcut) { problem = why; return true }
        problem = nil
        settings.dictation.shortcut = shortcut
        settings.dictation.trigger = .custom
        stop()
        return true
    }
}
