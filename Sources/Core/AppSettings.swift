import SwiftUI

enum Hand: String, Codable, CaseIterable { case left, right }
enum Appearance: String, Codable, CaseIterable { case system, light, dark }
enum Speed: String, Codable { case balanced, high_accuracy }
enum Style: String, Codable { case native, codemix }
/// How the voice is drawn while listening. Colorful is the original glow; Thin is a slim gradient along the screen's bottom edge.
enum Visualizer: String, Codable, CaseIterable, Identifiable {
    case colorful, thin
    var id: Self { self }
    var name: String { self == .colorful ? "Colorful" : "Thin gradient" }
}

/// Switches for the experimental features. All off until the person turns them on in Settings, Experimental.
struct Experimental: Codable, Equatable {
    var saveTranscripts = false
    var scriptConversion = false
    var translation = false
    var summary = false
    var languageHints = false
    var speakerLabels = false
    /// The language the person reads best, one of the 22 scheduled languages. Saved transcripts get a tab in it. Nil until chosen.
    var myLanguage: String?
    /// Mac only: the Transcribe and Meetings screens. Dictation is the app; these two are extras, off until switched on. Optional so
    /// settings saved before they existed still load.
    var transcribeTab: Bool?
    var meetingsTab: Bool?
    var showsTranscribe: Bool { transcribeTab ?? false }
    var showsMeetings: Bool { meetingsTab ?? false }
    /// Mac only: dictation in an Indian language is typed in English letters (Voice typing). Kept here so the saved choice still loads; optional so older settings still load.
    var englishLetters: Bool?
    var typesInEnglishLetters: Bool { englishLetters ?? false }
    /// Mac only: English dictation clean-up runs on every dictation, knows the app and your words, and may fix misheard words. Optional so older settings still load.
    var smartCleanup: Bool?
    var usesSmartCleanup: Bool { smartCleanup ?? false }
    var anyOn: Bool { saveTranscripts || scriptConversion || translation || summary || languageHints || speakerLabels }
}

struct SettingsData: Codable, Equatable {
    var onboarded = false
    /// Mac: the anonymous daily count of active users. Nil means on; it stays optional so older settings still load.
    var shareUsage: Bool?
    /// The service that listens. Nil until onboarding picks one.
    var provider: Provider?
    /// API keys never leave the device; both services can have one.
    var keys: [String: String] = [:]
    /// English on the Mac, where most dictation is in English; the person can pick any of the others.
    var language = "en"
    var hand: Hand = .right
    var appearance: Appearance = .system
    /// Speed or accuracy. Chariot only.
    var speed: Speed = .balanced
    /// English words in mixed speech: native script or English letters.
    var style: Style = .native
    /// English-word style for each online service, by service name. Nil until one is chosen; `style` above is what a service
    /// without its own choice uses, which also keeps the choice made before each service had its own.
    var styles: [String: Style]?
    var fontSize: Double = 32
    /// The glow's colour set. Nil means the standard one (Blue); it stays optional so settings saved before themes still load.
    var theme: GlowTheme?
    /// The voice visualizer. Nil means Colorful; it stays optional so settings saved before this option still load.
    var visualizer: Visualizer?
    /// Offline only: the model that was chosen. Nil until the person picks one, then the phone's recommendation is used.
    var offlineTier: OfflineTier?
    /// A service that was chosen but is not ready yet (Offline while its model downloads). The current service stays active
    /// until it is ready, and then this takes over.
    var pendingProvider: Provider?
    /// Experimental features. Nil means all off; it stays optional so settings saved before these existed still load.
    var experimental: Experimental?
    /// Keep the text of each recording on this device. Nil means on; optional so older saved settings still load.
    var saveTranscripts: Bool?
    /// Dictating into other apps, and meeting notes (Mac). Nil means the defaults; optional so older saved settings still load.
    var dictation: DictationSettings?
    var meetings: MeetingSettings?
}

@Observable
final class AppSettings {
    #if DEBUG
    // `-scratch` keeps a test run's settings apart from the real ones, so walking through onboarding changes nothing that matters.
    // `-demo` does the same: it sets a placeholder key and the Sarvam service, which must never be saved over the real settings.
    private static let account = CommandLine.arguments.contains("-scratch") || CommandLine.arguments.contains("-demo") ? "nativity.settings.scratch" : "nativity.settings.v1"
    #else
    private static let account = "nativity.settings.v1"
    #endif

    var data: SettingsData {
        didSet {
            if data != oldValue { Keychain.write(Self.account, (try? JSONEncoder().encode(data)) ?? Data()) }
            if data.appearance != oldValue.appearance { Self.applyAppearance(data.appearance) }
        }
    }

    init() {
        if let raw = Keychain.read(Self.account), let saved = try? JSONDecoder().decode(SettingsData.self, from: raw) {
            data = saved
        } else {
            data = SettingsData()
        }
        // Settings saved by an earlier `-demo` run: its placeholder key is not a key, and an online service with no key cannot be the
        // one in use, so the placeholder goes and the service falls back to Offline.
        if data.keys["sarvam"] == "debug-placeholder-key" { data.keys["sarvam"] = nil }
        if let p = data.provider, p.needsKey, !hasKey(p) { data.provider = .offline }
        #if DEBUG
        // `-reset` starts from a clean slate, to walk through onboarding again.
        if CommandLine.arguments.contains("-reset") { data = SettingsData() }
        if CommandLine.arguments.contains("-light") { data.appearance = .light }
        if CommandLine.arguments.contains("-dark") { data.appearance = .dark }
        // `-demo` jumps straight to the main screen with a placeholder key, for checking the UI.
        if CommandLine.arguments.contains("-demo") {
            data.onboarded = true
            data.provider = .sarvam
            data.keys["sarvam"] = "debug-placeholder-key"
            if CommandLine.arguments.contains("-lefty") { data.hand = .left }
            // `-offline` starts with the Offline service chosen; `-lang xx` and `-tier quick|accurate` set the language and model.
            let a = CommandLine.arguments
            if a.contains("-offline") { data.provider = .offline }
            if let i = a.firstIndex(of: "-visualizer"), i + 1 < a.count { data.visualizer = Visualizer(rawValue: a[i + 1]) }
            if let i = a.firstIndex(of: "-theme"), i + 1 < a.count { data.theme = GlowTheme(rawValue: a[i + 1]) }
            if let i = a.firstIndex(of: "-lang"), i + 1 < a.count { data.language = a[i + 1] }
            if let i = a.firstIndex(of: "-tier"), i + 1 < a.count { data.offlineTier = OfflineTier(rawValue: a[i + 1]) }
            // `-exp` switches the experimental features on; `-seed` adds two sample transcripts to look at.
            if a.contains("-exp") { data.experimental = Experimental(saveTranscripts: true, scriptConversion: true, translation: true, summary: true, languageHints: true, speakerLabels: false) }
            if let i = a.firstIndex(of: "-mylang"), i + 1 < a.count { data.experimental?.myLanguage = a[i + 1] }
            if a.contains("-seed") {
                let hindi = ["आज की meeting में हमने project की deadline पर बात की।", "सबसे पहले बजट की समीक्षा हुई और सबने सहमति दी।", "अगले हफ्ते तक रिपोर्ट तैयार करनी है।", "टीम को नया काम सौंपा गया और सबने सहमति दी।"]
                let odia = ["ମୋ ନାମ ଅସିତ ଏବଂ ମୁଁ ଭୁବନେଶ୍ୱରରେ ରୁହେ।", "ଆଜି ପାଗ ବହୁତ ଭଲ, ତେଣୁ ବଜାରକୁ ଯିବା।", "ଦୟାକରି ମୋତେ ରେଳ ଷ୍ଟେସନକୁ ଯିବା ବାଟ କୁହନ୍ତୁ।"]
                if TranscriptStore.shared.all().filter(\.isMeeting).isEmpty {
                    var m = SavedTranscript(date: Date().addingTimeInterval(-7200), language: "en", engine: "lite", segments: [
                        TranscriptSegment(text: "Let's start with the launch timeline.", start: 3), TranscriptSegment(text: "We agreed to ship the Mac app on Friday.", start: 41),
                        TranscriptSegment(text: "Asit will write the release notes.", start: 95)])
                    m.kind = "meeting"; m.title = "Launch sync"; m.notes = "Friday ship\nrelease notes"; m.source = "Zoom"; m.seconds = 1260
                    m.enhanced = "Summary\nThe team agreed to ship the Mac app on Friday.\n\nKey points\n• Launch timeline reviewed\n• Mac app ships Friday\n\nAction items\n• Asit writes the release notes"
                    m.summaryMethod = "appleModel"
                    try? TranscriptStore.shared.save(m)
                }
                if TranscriptStore.shared.all().isEmpty {
                    try? TranscriptStore.shared.save(SavedTranscript(date: Date().addingTimeInterval(-3600), language: "hi", engine: "quick", segments: hindi.map { TranscriptSegment(text: $0) }))
                    try? TranscriptStore.shared.save(SavedTranscript(language: "or", engine: "accurate", segments: odia.map { TranscriptSegment(text: $0) }))
                }
            }
        }
        #endif
    }

    /// How the service writes English words in mixed speech. Each online service remembers its own choice.
    func style(for provider: Provider) -> Style { data.styles?[provider.rawValue] ?? data.style }

    func setStyle(_ style: Style, for provider: Provider) {
        var all = data.styles ?? [:]
        all[provider.rawValue] = style
        data.styles = all
    }

    var sharesUsage: Bool { data.shareUsage ?? true }
    var experimental: Experimental {
        get { data.experimental ?? Experimental() }
        set { data.experimental = newValue }
    }
    var dictation: DictationSettings {
        get { data.dictation ?? DictationSettings() }
        set { data.dictation = newValue }
    }
    var meetings: MeetingSettings {
        get { data.meetings ?? MeetingSettings() }
        set { data.meetings = newValue }
    }
    /// Recordings on the Transcribe screen are kept, unless the person switched that off on the Saved transcripts page.
    var saveTranscripts: Bool {
        get { data.saveTranscripts ?? true }
        set { data.saveTranscripts = newValue }
    }
    var theme: GlowTheme { data.theme ?? .standard }
    var visualizer: Visualizer { data.visualizer ?? .colorful }
    var language: Lang { Languages.byId(data.language) }
    func key(_ p: Provider) -> String { data.keys[p.rawValue] ?? "" }
    func hasKey(_ p: Provider) -> Bool { !key(p).isEmpty }

    /// The offline model to use: the one chosen, falling back where a language has no model of that kind. Before anything is
    /// chosen, a Quick or Accurate model that is already on the phone keeps being used, so an update never changes what people
    /// have; otherwise Lite, the default.
    var offlineTier: OfflineTier {
        let catalog = OfflineCatalog.shared
        if let chosen = data.offlineTier { return catalog.effectiveTier(chosen, language: data.language) }
        let alreadyThere: OfflineTier? = MainActor.assumeIsolated {
            // Best first. Measured on real speech in 14 languages (FLEURS), XL and SraVaani make about half the mistakes of Quick.
            [OfflineTier.accurate, .vaani, .quick].first { tier in
                catalog.package(tier, language: data.language).map { OfflineModelStore.shared.isInstalled($0) } ?? false
            }
        }
        return catalog.effectiveTier(alreadyThere ?? .recommended, language: data.language)
    }

    var offlinePackage: OfflinePackage? { OfflineCatalog.shared.package(offlineTier, language: data.language) }

    /// Chooses Offline: it becomes the active service at once only if its model is ready or there is nothing else usable to
    /// fall back on. Otherwise the current service keeps listening and Offline waits for its download.
    func chooseOffline() {
        if isReady(.offline) {
            data.provider = .offline
            data.pendingProvider = nil
        } else if let current = data.provider, current != .offline, isReady(current) {
            data.pendingProvider = .offline
        } else {
            data.provider = .offline
            data.pendingProvider = nil
        }
    }

    /// Chooses an online service, which also cancels a pending switch to Offline.
    func choose(_ p: Provider) {
        data.provider = p
        data.pendingProvider = nil
    }

    /// Makes a waiting service active once it has become ready. Safe to call at any time.
    func applyPendingIfReady() {
        guard let pending = data.pendingProvider else { return }
        if isReady(pending) {
            data.provider = pending
            data.pendingProvider = nil
        }
    }

    /// After the active offline model is removed, goes back to an online service that is set up, if there is one.
    func offlineModelRemoved() {
        data.pendingProvider = nil
        guard data.provider == .offline, !isReady(.offline) else { return }
        if let fallback = Provider.allCases.first(where: { $0.needsKey && hasKey($0) }) { data.provider = fallback }
    }

    /// English is being read by Apple's on-device model (chosen in Settings, Dictation) rather than Parakeet.
    var usesAppleEnglish: Bool {
        guard data.language == "en", data.provider == .offline, dictation.englishEngine == .apple else { return false }
        if #available(macOS 26.0, iOS 26.0, *) { return true }
        return false
    }

    /// Whether a service is set up and ready to listen: a key for the online ones, a downloaded model for Offline.
    func isReady(_ p: Provider) -> Bool {
        if p.needsKey { return hasKey(p) }
        if usesAppleEnglish { return true }
        guard let package = offlinePackage else { return false }
        return MainActor.assumeIsolated { OfflineModelStore.shared.isInstalled(package) }
    }
    func setKey(_ p: Provider, _ value: String) { data.keys[p.rawValue] = value.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Light, Dark or the Mac's own setting, for every window of the app.
    ///
    /// It is set on the application, not with `preferredColorScheme`: that one pins each window to Light or Dark when it is given a
    /// value, and giving it nil afterwards does not let go, so going from Light back to System left the window light (and half
    /// dark) while the Mac was dark. A nil application appearance follows the system.
    static func applyAppearance(_ appearance: Appearance) {
        #if os(macOS)
        let value: NSAppearance? = switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        DispatchQueue.main.async { NSApplication.shared.appearance = value }
        #endif
    }

    var colorScheme: ColorScheme? {
        switch data.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
