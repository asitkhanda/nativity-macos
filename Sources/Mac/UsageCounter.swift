import Foundation
import TelemetryDeck

/// Anonymous counts of how many people use Nativity, so we can tell whether it is used and which versions are out there.
///
/// Once a day the app sends one note, "Nativity.active", through TelemetryDeck (a privacy-first service that stores no names, emails or
/// device identifiers). It carries only what the service adds itself: the app version, the macOS version, the Mac model and the
/// language and region, with a code made on this Mac that cannot be traced back to the person. Nothing said, typed, saved or set
/// in the app is ever sent. It can be turned off in Settings, About, and it never runs in test or demo copies.
@MainActor
enum UsageCounter {
    private static var started = false
    private static let lastKey = "nativity.usageCounter.lastDay"

    /// The TelemetryDeck app ID, kept in Info.plist. Empty until one is added, and then nothing is ever sent.
    private static var appID: String { (Bundle.main.object(forInfoDictionaryKey: "TelemetryDeckAppID") as? String) ?? "" }

    /// Counts today's use, at most once a day, if the person has not turned it off.
    static func checkIn(_ settings: AppSettings) {
        guard settings.sharesUsage, settings.data.onboarded, !appID.isEmpty else { return }
        #if DEBUG
        // Your own testing must not count as users, unless a run asks for it.
        guard CommandLine.arguments.contains("-telemetry") else { return }
        #endif
        let day = ISO8601DateFormatter().string(from: Date()).prefix(10)
        guard UserDefaults.standard.string(forKey: lastKey) != String(day) else { return }
        if !started {
            TelemetryDeck.initialize(config: .init(appID: appID))
            started = true
        }
        TelemetryDeck.signal("Nativity.active")
        UserDefaults.standard.set(String(day), forKey: lastKey)
        Diagnostics.log("usage count sent for \(day)")
    }
}
