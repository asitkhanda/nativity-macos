import Foundation
import Darwin
import TelemetryDeck

/// A crash leaves a tiny note on this Mac (only the signal number, such as 11), and the next time Nativity opens, if the person shares
/// anonymous usage counts, it sends one "Nativity.crashed" count. No stack trace, no file names, no text, nothing said or typed.
/// The system's own crash report is still made as before: the handler writes the note and then lets the crash carry on.
private nonisolated(unsafe) var crashNotePath: UnsafeMutablePointer<CChar>?

private func nativityCrashHandler(_ sig: Int32) {
    if let path = crashNotePath {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        if fd >= 0 {
            var n = sig
            _ = write(fd, &n, MemoryLayout<Int32>.size)
            close(fd)
        }
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

@MainActor
enum CrashReporter {
    private static var noteURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Nativity", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("last-crash")
    }

    /// Starts listening for crashes, and reports one from the last run if there was one. Call once at launch.
    static func start(_ settings: AppSettings) {
        #if DEBUG
        // A debugger stops on these signals; leave them alone unless a run asks for telemetry.
        guard CommandLine.arguments.contains("-telemetry") else { return }
        #endif
        let url = noteURL
        crashNotePath = strdup(url.path)
        for sig in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] { signal(sig, nativityCrashHandler) }

        guard let data = try? Data(contentsOf: url), data.count == MemoryLayout<Int32>.size else { return }
        let sig = data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        try? FileManager.default.removeItem(at: url)
        guard UsageCounter.canSend(settings) else { return }
        UsageCounter.startIfNeeded()
        TelemetryDeck.signal("Nativity.crashed", parameters: ["signal": String(sig)])
        Diagnostics.log("crash count sent (signal \(sig))")
    }
}
