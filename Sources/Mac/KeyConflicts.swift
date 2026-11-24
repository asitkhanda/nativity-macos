import AppKit
import SwiftUI

/// Other things on the Mac that may already be using the dictation key: another dictation or meeting app that is running, or
/// macOS itself, which gives the Globe key its own jobs. Either can swallow the key or react at the same time as Nativity.
enum KeyConflicts {
    /// Apps known to listen for a held key (dictation tools, meeting recorders, key remappers), by the name they run under.
    private static let names = ["Wispr", "Granola", "Superwhisper", "MacWhisper", "Talon", "Aqua Voice", "Willow", "VoiceInk", "Spokenly",
                                "BetterTouchTool", "Karabiner", "Hammerspoon", "Keyboard Maestro"]

    /// The running apps that may share the key.
    static func apps() -> [String] {
        var found: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            guard let name = app.localizedName, app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  !name.localizedCaseInsensitiveContains("helper"), !name.localizedCaseInsensitiveContains("dock extra"),
                  let match = names.first(where: { name.localizedCaseInsensitiveContains($0) }) else { continue }
            // One entry per product, under its plain name.
            if !found.contains(match) { found.append(match) }
        }
        return found
    }

    /// What macOS does when the Globe (fn) key is pressed alone: 0 nothing, 1 change input source, 2 emoji, 3 dictation.
    static var globeAction: Int {
        // Not set at all means the macOS default, which gives the Globe key a job (emoji or input source), so it counts as busy.
        guard let value = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int else { return 2 }
        return value
    }

    /// macOS's own Dictation is switched on. Its shortcut is by default Globe (fn) pressed twice, which is also how hands-free starts here,
    /// so both would type at once: macOS's rougher text first, then ours.
    static var systemDictationOn: Bool {
        UserDefaults(suiteName: "com.apple.assistant.support")?.bool(forKey: "Dictation Enabled") ?? false
    }

    static var globeIsBusy: Bool { globeAction != 0 }

    /// Sets "Press Globe key to" to Do Nothing, the same as the choice in System Settings, Keyboard. Returns whether macOS now reports it.
    @discardableResult
    static func freeGlobeKey() -> Bool {
        let domain = "com.apple.HIToolbox" as CFString
        CFPreferencesSetValue("AppleFnUsageType" as CFString, 0 as CFNumber, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return !globeIsBusy
    }

    static func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
}

/// A short, general caution, shown only where the key is chosen (Settings and setup) and only when something else on the Mac may be
/// listening for it. It names no app. It can be dismissed for good, and the Globe-key note appears only while macOS still gives
/// that key a job of its own.
struct KeyConflictNotice: View {
    @Environment(AppSettings.self) private var settings
    /// Only the fn-key problems that stop dictation working (the Globe key and macOS Dictation), never the dismissible other-apps caution.
    var essentialOnly = false
    @AppStorage("keyNotice.dismissed") private var dismissed = false
    @State private var others = false
    @State private var globe = false
    /// The key was freed from this screen, so say so instead of just removing the note.
    @State private var freed = false

    var body: some View {
        let trigger = settings.dictation.trigger
        VStack(spacing: 10) {
            if others, !dismissed, !essentialOnly {
                NvNote(symbol: "exclamationmark.triangle",
                       text: "Another app on this Mac may also be listening for \(trigger == .fn ? "the fn key" : "this key"). If holding it does nothing here, quit that app or choose another key.",
                       action: ("Got it", { dismissed = true }), warning: true)
            }
            if trigger == .fn, KeyConflicts.systemDictationOn {
                NvNote(symbol: "mic.badge.xmark", text: "macOS Dictation is on, and its shortcut can be fn pressed twice. If you double-tap fn here, the Mac may type its own text as well as ours. Turn its shortcut off, or choose another key.",
                       action: ("Open Keyboard settings", KeyConflicts.openKeyboardSettings), warning: true)
            }
            if trigger == .fn, globe {
                NvNote(symbol: "globe", text: "macOS also uses the Globe key, so holding it can open the emoji picker. Nativity can set \"Press 🌐 key to\" to Do Nothing for you.",
                       action: ("Free up the key", { if !KeyConflicts.freeGlobeKey() { KeyConflicts.openKeyboardSettings() }; refresh() }), warning: true)
            } else if trigger == .fn, freed {
                NvNote(symbol: "checkmark.circle", text: "The Globe key is free, so holding fn only dictates.", action: nil, warning: false)
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        let wasBusy = globe
        others = !KeyConflicts.apps().isEmpty; globe = KeyConflicts.globeIsBusy
        if wasBusy, !globe { freed = true }
    }
}
