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
        case microphone, accessibility, inputMonitoring
        var id: String { rawValue }

        var title: String {
            switch self {
            case .microphone: "Microphone"
            case .accessibility: "Accessibility"
            case .inputMonitoring: "Input Monitoring"
            }
        }
        /// What it is for, in one plain line.
        var reason: String {
            switch self {
            case .microphone: "To hear you."
            case .accessibility: "To type your words into the app you are in."
            case .inputMonitoring: "To notice when you hold your dictation key."
            }
        }
        var settingsURL: URL {
            let pane: String
            switch self {
            case .microphone: pane = "Privacy_Microphone"
            case .accessibility: pane = "Privacy_Accessibility"
            case .inputMonitoring: pane = "Privacy_ListenEvent"
            }
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
        }
    }

    private(set) var microphone = false
    private(set) var accessibility = false
    private(set) var inputMonitoring = false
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
        }
    }

    func refresh() {
        // Two system APIs report the microphone, and in a running app they can disagree for a while after the popup is
        // answered. Either one saying "yes" is a yes; only a refusal from both counts as denied.
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        let record = AVAudioApplication.shared.recordPermission
        microphone = mic == .authorized || record == .granted
        microphoneDenied = !microphone && (mic == .denied || mic == .restricted || record == .denied)
        accessibility = AXIsProcessTrusted()
        inputMonitoring = CGPreflightListenEventAccess()
        if accessibility && inputMonitoring { PermissionDragHelper.shared.hide() }
    }

    /// Asks for one permission: the system's own prompt where there is one, otherwise System Settings.
    func request(_ k: Kind) {
        switch k {
        case .microphone:
            if microphoneDenied { open(k) } else {
                // Ask through the same API that is read back, then read again a moment later in case macOS is slow to update.
                Task {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                    refresh()
                    try? await Task.sleep(for: .milliseconds(600))
                    refresh()
                }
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

    /// Everything dictation needs.
    var dictationReady: Bool {
        #if DEBUG
        if CommandLine.arguments.contains("-noperms") { return false }
        #endif
        return microphone && accessibility && inputMonitoring
    }
}
