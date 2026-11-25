#if os(macOS)
import SwiftUI

extension Notification.Name {
    static let nvToggleListening = Notification.Name("nativity.toggleListening")
    static let nvClearTranscript = Notification.Name("nativity.clearTranscript")
    static let nvOpenSettings = Notification.Name("nativity.openSettings")
    static let nvOpenSaved = Notification.Name("nativity.openSaved")
    static let nvOpenLicences = Notification.Name("nativity.openLicences")
}

/// The Mac's menu bar: listening, clearing and copying, with the usual shortcuts.
struct NativityCommands: Commands {
    let tr: Transcriber
    let settings: AppSettings

    init(tr: Transcriber, settings: AppSettings) {
        self.tr = tr
        self.settings = settings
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
        CommandGroup(replacing: .newItem) {
            Button(tr.isActive ? "Stop Listening" : "Start Listening") { NotificationCenter.default.post(name: .nvToggleListening, object: nil) }
                .keyboardShortcut("r", modifiers: .command)
            Divider()
            Button("Saved Transcripts") { NotificationCenter.default.post(name: .nvOpenSaved, object: nil) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!settings.experimental.saveTranscripts)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Transcript") { Platform.copy(tr.text) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!tr.hasText)
            Button("Clear Transcript…") { NotificationCenter.default.post(name: .nvClearTranscript, object: nil) }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!tr.hasText)
        }
        CommandGroup(replacing: .help) {
            Button("Open-source Licences") { NotificationCenter.default.post(name: .nvOpenLicences, object: nil) }
        }
    }
}
#endif
