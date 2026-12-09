#if os(macOS)
import SwiftUI

extension Notification.Name {
    static let nvOpenSettings = Notification.Name("nativity.openSettings")
    static let nvOpenLicences = Notification.Name("nativity.openLicences")
}

/// The Mac's menu bar: update check, Settings and licences. Dictation is driven by its hotkey, not the menus.
struct NativityCommands: Commands {
    init() {
        // Built with the app's menus at launch, so the updater starts then and keeps its daily check.
        MainActor.assumeIsolated { AppUpdater.start() }
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            CheckForUpdatesButton()
        }
        // Settings live inside the main window, as on iPhone, so the system's own Settings window has nothing to show.
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { NotificationCenter.default.post(name: .nvOpenSettings, object: nil) }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .help) {
            Button("Open-source Licences") { NotificationCenter.default.post(name: .nvOpenLicences, object: nil) }
        }
    }
}
#endif
