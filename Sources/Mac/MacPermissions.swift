import AppKit
import AVFoundation
import EventKit
import SwiftUI

/// The things macOS makes you allow by hand, and a live reading of each. They are read again whenever the app comes to the
/// front, because the only way to grant most of them is in System Settings, and people come straight back.
@MainActor @Observable
final class MacPermissions {
    static let shared = MacPermissions()

    enum Kind: String, CaseIterable, Identifiable {
        case microphone, accessibility, inputMonitoring, systemAudio, calendar
        var id: String { rawValue }

        var title: String {
            switch self {
            case .microphone: "Microphone"
            case .accessibility: "Accessibility"
            case .inputMonitoring: "Input Monitoring"
            case .systemAudio: "System audio"
            case .calendar: "Calendar"
            }
        }
        /// What it is for, in one plain line.
        var reason: String {
            switch self {
            case .microphone: "To hear you."
            case .accessibility: "To type your words into the app you are in."
            case .inputMonitoring: "To notice when you hold your dictation key."
            case .systemAudio: "To hear the other people on a call."
            case .calendar: "To name your meeting notes after the event."
            }
        }
        var settingsURL: URL {
            let pane: String
            switch self {
            case .microphone: pane = "Privacy_Microphone"
            case .accessibility: pane = "Privacy_Accessibility"
            case .inputMonitoring: pane = "Privacy_ListenEvent"
            case .systemAudio: pane = "Privacy_AudioCapture"
            case .calendar: pane = "Privacy_Calendars"
            }
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
        }
    }

    private(set) var microphone = false
    private(set) var accessibility = false
    private(set) var inputMonitoring = false
    private(set) var calendar = false
    /// System audio has no way to ask "am I allowed?", so it is true once real sound has been heard from the Mac's output.
    private(set) var systemAudio = UserDefaults.standard.bool(forKey: "nativity.systemAudioVerified")
    /// The microphone was refused, as opposed to not asked yet.
    private(set) var microphoneDenied = false

    private var activeObserver: NSObjectProtocol?

    init() {
        refresh()
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func granted(_ k: Kind) -> Bool {
        #if DEBUG
        // `-noperms` shows every permission as not yet given, to check the screens that ask for them.
        if CommandLine.arguments.contains("-noperms") { return false }
        #endif
        switch k {
        case .microphone: return microphone
        case .accessibility: return accessibility
        case .inputMonitoring: return inputMonitoring
        case .systemAudio: return systemAudio
        case .calendar: return calendar
        }
    }

    func refresh() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        microphone = mic == .authorized
        microphoneDenied = mic == .denied || mic == .restricted
        accessibility = AXIsProcessTrusted()
        inputMonitoring = CGPreflightListenEventAccess()
        calendar = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        if accessibility && inputMonitoring { PermissionDragHelper.shared.hide() }
    }

    /// Asks for one permission: the system's own prompt where there is one, otherwise System Settings.
    func request(_ k: Kind) {
        switch k {
        case .microphone:
            if microphoneDenied { open(k) } else {
                Task { _ = await AVAudioApplication.requestRecordPermission(); refresh() }
            }
        case .accessibility:
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(opts) { helperSoon(k) }
        case .inputMonitoring:
            // Asking, and trying to listen, are what put Nativity in System Settings' list. If it still is not there, the
            // drag helper lets the person drop it in.
            if !CGRequestListenEventAccess() {
                HotkeyMonitor.register()
                open(k)
            }
        case .systemAudio:
            // Starting the capture is what makes macOS ask.
            Task { _ = await SystemAudioProbe.run(); }
        case .calendar:
            Task { _ = try? await EKEventStore().requestFullAccessToEvents(); refresh() }
        }
    }

    func open(_ k: Kind) {
        NSWorkspace.shared.open(k.settingsURL)
        if k == .accessibility || k == .inputMonitoring { helperSoon(k) }
    }

    private func helperSoon(_ k: Kind) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if !granted(k) { PermissionDragHelper.shared.show(for: k) }
        }
    }

    func markSystemAudioVerified() {
        systemAudio = true
        UserDefaults.standard.set(true, forKey: "nativity.systemAudioVerified")
    }

    /// Everything dictation needs.
    var dictationReady: Bool {
        #if DEBUG
        if CommandLine.arguments.contains("-noperms") { return false }
        #endif
        return microphone && accessibility && inputMonitoring
    }
}

/// Listens to the Mac's output for a couple of seconds, which makes macOS ask for system-audio access the first time, and says
/// whether any sound came through. Used by the setup step and Settings.
@MainActor
enum SystemAudioProbe {
    static func run(seconds: Double = 2.5) async -> Bool {
        let tap = SystemAudioCapture()
        var peak = 0.0
        tap.onChunk = { _, level in peak = max(peak, level) }
        do { try tap.start() } catch { return false }
        try? await Task.sleep(for: .seconds(seconds))
        tap.stop()
        if peak > 0.0008 { MacPermissions.shared.markSystemAudioVerified(); return true }
        return false
    }
}
