#if os(macOS)
import Observation
import Sparkle
import SwiftUI

/// In-app updates through Sparkle. Each release publishes an EdDSA-signed appcast (see `SUFeedURL` in config/Info.plist).
/// Sparkle asks the user once whether to check automatically (daily); updates are only downloaded and installed when the user
/// agrees, either per update from its alert or for good with "Automatically download and install updates".
@MainActor @Observable
final class AppUpdater {
    static let shared = AppUpdater()

    @ObservationIgnored private let controller: SPUStandardUpdaterController
    private(set) var canCheckForUpdates = false
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    /// Mirrors Sparkle's own setting (saved by Sparkle as SUAutomaticallyUpdate), so the toggle and Sparkle's alerts agree.
    var automaticallyInstalls: Bool {
        didSet {
            guard automaticallyInstalls != oldValue else { return }
            if automaticallyInstalls { updater.automaticallyChecksForUpdates = true }
            updater.automaticallyDownloadsUpdates = automaticallyInstalls
        }
    }

    private var updater: SPUUpdater { controller.updater }

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        automaticallyInstalls = controller.updater.automaticallyDownloadsUpdates
        observations = [
            controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] u, _ in
                let can = u.canCheckForUpdates
                Task { @MainActor in self?.canCheckForUpdates = can }
            },
            controller.updater.observe(\.automaticallyDownloadsUpdates, options: [.new]) { [weak self] u, _ in
                let on = u.automaticallyDownloadsUpdates
                Task { @MainActor in if self?.automaticallyInstalls != on { self?.automaticallyInstalls = on } }
            },
        ]
    }

    /// Starts the updater at launch (it schedules the daily check), without showing anything.
    static func start() { _ = shared }

    func checkForUpdates() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

/// "Check for Updates…", for the app menu.
struct CheckForUpdatesButton: View {
    private let updater = AppUpdater.shared

    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }
}
#endif
