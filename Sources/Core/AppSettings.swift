import SwiftUI

enum Hand: String, Codable, CaseIterable { case left, right }
enum Appearance: String, Codable, CaseIterable { case system, light, dark }
enum Speed: String, Codable { case balanced, high_accuracy }
enum Style: String, Codable { case native, codemix }

/// Switches for the experimental features, all off until the person turns them on. Settings saved by older versions carried more
/// keys (translation, summary, language hints, speaker labels, saved transcripts); they are simply ignored when loading.
struct Experimental: Codable, Equatable {
    /// Dictation in an Indian language is typed in English letters (Voice typing). Optional so older settings still load.
    var englishLetters: Bool?
    var typesInEnglishLetters: Bool { englishLetters ?? false }
    /// Smart clean-up: English dictation clean-up runs on every dictation, knows the app and your words, and may fix misheard words.
    /// On unless the person switched it off; optional so older settings still load (an unset value counts as on).
    var smartCleanup: Bool?
    var usesSmartCleanup: Bool { smartCleanup ?? true }
    /// True when any experimental switch is on.
    var anyOn: Bool { typesInEnglishLetters }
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
    /// Offline only: the model that was chosen. Nil until the person picks one, then the phone's recommendation is used.
    var offlineTier: OfflineTier?
    /// Offline only: a model chosen for one language (the person accepted "read more precisely" advice when switching to it). It
    /// wins over `offlineTier` for that language. Nil until one is chosen; optional so older saved settings still load.
    var languageTiers: [String: OfflineTier]?
    /// A service that was chosen but is not ready yet (Offline while its model downloads). The current service stays active
    /// until it is ready, and then this takes over.
    var pendingProvider: Provider?
    /// Experimental features. Nil means all off; it stays optional so settings saved before these existed still load.
    var experimental: Experimental?
    /// Keep the text of each recording on this device. Nil means on; optional so older saved settings still load.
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
            if let i = a.firstIndex(of: "-theme"), i + 1 < a.count { data.theme = GlowTheme(rawValue: a[i + 1]) }
            // `-cleanup apple|writer|automatic` picks the dictation clean-up model, to compare them without the settings screen.
            if let i = a.firstIndex(of: "-cleanup"), i + 1 < a.count, let e = CleanupEngine(rawValue: a[i + 1]) {
                var d = data.dictation ?? DictationSettings(); d.cleanupEngine = e; data.dictation = d
            }
            if let i = a.firstIndex(of: "-lang"), i + 1 < a.count { data.language = a[i + 1] }
            if let i = a.firstIndex(of: "-tier"), i + 1 < a.count { data.offlineTier = OfflineTier(rawValue: a[i + 1]) }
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
    var theme: GlowTheme { data.theme ?? .standard }
    var language: Lang { Languages.byId(data.language) }
    func key(_ p: Provider) -> String { data.keys[p.rawValue] ?? "" }
    func hasKey(_ p: Provider) -> Bool { !key(p).isEmpty }

    /// The offline model to use: the one chosen, falling back where a language has no model of that kind. Before anything is
    /// chosen, a Quick or Accurate model that is already on the phone keeps being used, so an update never changes what people
    /// have; otherwise Lite, the default.
    var offlineTier: OfflineTier {
        let catalog = OfflineCatalog.shared
        if let chosen = data.languageTiers?[data.language] ?? data.offlineTier { return catalog.effectiveTier(chosen, language: data.language) }
        let alreadyThere: OfflineTier? = MainActor.assumeIsolated {
            // Best first. Measured on real speech in 14 languages (FLEURS), XL and SraVaani make about half the mistakes of Quick.
            [OfflineTier.accurate, .vaani, .quick].first { tier in
                catalog.package(tier, language: data.language).map { OfflineModelStore.shared.isInstalled($0) } ?? false
            }
        }
        return catalog.effectiveTier(alreadyThere ?? .recommended, language: data.language)
    }

    /// The name of the offline model that reads the chosen language: for English the speech model in use (Cohere Nano, Apple or Parakeet).
    var offlineModelName: String { data.language == "en" ? resolvedEnglishEngine.name : offlineTier.title }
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

    /// The English model that will really read: the one chosen, or the next best while the chosen one is not on this Mac. Cohere Nano
    /// (the default) falls back to Apple's model where there is one, so dictation works while it downloads, and to Parakeet otherwise.
    var resolvedEnglishEngine: EnglishModelChoice {
        let appleThere: Bool = { if #available(macOS 26.0, iOS 26.0, *) { return true }; return false }()
        // Reading the packs' state here makes screens that ask refresh when a download finishes.
        _ = MainActor.assumeIsolated { PackStore.shared.state(.cohere); PackStore.shared.state(.parakeet) }
        let parakeetThere = CoreMLEnglishEngine.parakeet.isInstalled
        switch dictation.englishEngine {
        case .cohere:
            if CoreMLEnglishEngine.cohere.isInstalled { return .cohere }
            return appleThere ? .apple : .parakeet
        case .apple: return appleThere ? .apple : .parakeet
        case .parakeet:
            if parakeetThere { return .parakeet }
            // The one chosen is still downloading: read with what is already here.
            if CoreMLEnglishEngine.cohere.isInstalled { return .cohere }
            return appleThere ? .apple : .parakeet
        }
    }

    /// English is being read by Apple's on-device model rather than Cohere Nano or Parakeet.
    var usesAppleEnglish: Bool { data.language == "en" && data.provider == .offline && resolvedEnglishEngine == .apple }

    /// English is being read by Cohere Nano (chosen in Settings, Dictation, and only while its files are installed).
    var usesCohereEnglish: Bool { data.language == "en" && data.provider == .offline && resolvedEnglishEngine == .cohere }

    /// English is being read by Parakeet (chosen in Settings, Dictation, and only while its files are installed).
    var usesParakeetEnglish: Bool { data.language == "en" && data.provider == .offline && resolvedEnglishEngine == .parakeet && CoreMLEnglishEngine.parakeet.isInstalled }

    /// Whether a service is set up and ready to listen: a key for the online ones, a downloaded model for Offline.
    func isReady(_ p: Provider) -> Bool {
        if p.needsKey { return hasKey(p) }
        if usesAppleEnglish || usesCohereEnglish || usesParakeetEnglish { return true }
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
