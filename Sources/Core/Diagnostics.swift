import Foundation
import Observation

/// A small log kept only on this phone, for checking how fast offline transcription is. Nothing is sent anywhere.
///
/// It is switched on by tapping the version number at the bottom of Settings five times. While on, the main screen shows the
/// latest reading, and Settings can copy the whole log so it can be shared by hand.
@MainActor @Observable
final class Diagnostics {
    static let shared = Diagnostics()
    private static let key = "nativity.diagnostics.enabled"

    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }
    /// The newest reading, one line, for the on-screen readout.
    private(set) var latest = ""
    @ObservationIgnored private(set) var lines: [String] = []

    private init() { enabled = UserDefaults.standard.bool(forKey: Self.key) }

    func record(_ line: String, headline: String? = nil) {
        guard enabled else { return }
        lines.append(line)
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
        if let headline { latest = headline }
    }

    func clear() { lines.removeAll(); latest = "" }

    var report: String { lines.joined(separator: "\n") }
}
