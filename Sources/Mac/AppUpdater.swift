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

    /// Tells the updater's events to this app: when a check the person asked for finds nothing, What's new opens (the update alert itself
    /// carries the release notes, written into the appcast from `CHANGELOG.md`).
    @ObservationIgnored private let events = UpdaterEvents()

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: events, userDriverDelegate: nil)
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
        events.userAsked = true
        controller.checkForUpdates(nil)
    }

    /// The first launch of a new version shows What's new, once. A fresh install shows nothing: there is nothing new to someone who has never had it.
    static func showWhatsNewAfterUpdate() {
        let key = "whatsnew.lastSeenVersion"
        let defaults = UserDefaults.standard
        let last = defaults.string(forKey: key)
        defaults.set(AppInfo.version, forKey: key)
        guard let last, last != AppInfo.version else { return }
        WhatsNewRequest.pending = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if WhatsNewRequest.pending { NotificationCenter.default.post(name: .nvOpenWhatsNew, object: nil) }
        }
    }
}

/// Asks for What's new to be opened. `pending` stays set until a window has shown it, so a window opened later still does.
enum WhatsNewRequest { @MainActor static var pending = false }

extension Notification.Name { static let nvOpenWhatsNew = Notification.Name("nativity.openWhatsNew") }

/// Sparkle's events. `userAsked` is set by "Check for Updates…" so that the quiet daily check never opens a window.
final class UpdaterEvents: NSObject, SPUUpdaterDelegate, @unchecked Sendable {
    nonisolated(unsafe) var userAsked = false

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        guard userAsked else { return }
        userAsked = false
        Task { @MainActor in
            WhatsNewRequest.pending = true
            NotificationCenter.default.post(name: .nvOpenWhatsNew, object: nil)
        }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { userAsked = false }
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
