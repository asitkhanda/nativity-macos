import Foundation
import Observation

/// A small log kept only on this Mac, for checking how Nativity is doing. Nothing is sent anywhere.
///
/// It is switched on by tapping the version number on the About page five times. While on, the main screen shows the latest
/// reading and every line is also written to a file in the Logs folder, which About shows and can open in Finder.
@MainActor @Observable
final class Diagnostics {
    static let shared = Diagnostics()
    private static let key = "nativity.diagnostics.enabled"
    /// A log file is closed at this size and a new one started; one older file is kept.
    private static let maxFileBytes = 1_000_000

    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            UserDefaults.standard.set(enabled, forKey: Self.key)
            record(enabled ? "debug mode on" : "debug mode off", force: true)
        }
    }
    /// The newest reading, one line, for the on-screen readout.
    private(set) var latest = ""
    @ObservationIgnored private(set) var lines: [String] = []

    private init() { enabled = UserDefaults.standard.bool(forKey: Self.key) }

    // MARK: Where the log lives

    /// `~/Library/Logs/Nativity`, where Console and Finder expect an app's logs.
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Nativity", isDirectory: true)
    }
    static var fileURL: URL { directory.appendingPathComponent("nativity.log") }
    /// The path as people read it: `~/Library/Logs/Nativity/nativity.log`.
    static var displayPath: String { (fileURL.path as NSString).abbreviatingWithTildeInPath }

    // MARK: Recording

    /// Records a line from anywhere. It is dropped unless debug mode is on.
    nonisolated static func log(_ line: String) {
        Task { @MainActor in shared.record(line) }
    }

    func record(_ line: String, headline: String? = nil, force: Bool = false) {
        guard enabled || force else { return }
        lines.append(line)
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
        if let headline { latest = headline }
        append(line)
    }

    func clear() {
        lines.removeAll(); latest = ""
        let fm = FileManager.default
        try? fm.removeItem(at: Self.fileURL)
        try? fm.removeItem(at: Self.directory.appendingPathComponent("nativity.1.log"))
    }

    /// The whole log as text: what is on disk, so a run that was closed and reopened is still in it.
    var report: String {
        let old = (try? String(contentsOf: Self.directory.appendingPathComponent("nativity.1.log"), encoding: .utf8)) ?? ""
        let now = (try? String(contentsOf: Self.fileURL, encoding: .utf8)) ?? ""
        let both = old + now
        return both.isEmpty ? lines.joined(separator: "\n") : both
    }

    // MARK: The file

    @ObservationIgnored private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    private func append(_ line: String) {
        let fm = FileManager.default
        let dir = Self.directory, file = Self.fileURL
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if let size = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, size > Self.maxFileBytes {
                let old = dir.appendingPathComponent("nativity.1.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: file, to: old)
            }
            if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\(Self.stamp.string(from: Date())) \(line)\n".utf8))
        } catch {
            // The log must never get in the way of the app.
        }
    }
}
