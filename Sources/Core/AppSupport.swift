import Foundation

/// The folder the app keeps its files in. If the system cannot give one (a locked-down or damaged account), the temporary folder stands
/// in, so the app still opens and works for the session instead of crashing at launch.
enum AppSupport {
    nonisolated static var base: URL {
        #if DEBUG
        // `NV_SUPPORT_DIR=<folder>` keeps a test run's models and packs in another folder (not the keychain), to see what a fresh Mac sees.
        if let dir = ProcessInfo.processInfo.environment["NV_SUPPORT_DIR"] { return URL(fileURLWithPath: dir, isDirectory: true) }
        #endif
        return (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
    }

    /// `Application Support/Nativity`, created if needed.
    nonisolated static var folder: URL {
        let dir = base.appendingPathComponent("Nativity", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
