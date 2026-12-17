import Foundation

/// Switching the dictation language from the menu bar. It makes sure the model for the new language is on its way, and tells the person
/// in plain words what is being downloaded. Nativity downloads IndicConformer (or the only model that reads the language) by itself;
/// when another model read the language clearly better in our tests, that is offered with its size, and downloaded only if the person
/// says yes. Shruti, IndicConformer XL and SraVaani are never fetched unasked.
@MainActor @Observable
final class LanguageSwitch {
    static let shared = LanguageSwitch()

    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        /// A better model for this language, offered and not yet downloaded.
        var offer: Offer?
    }
    struct Offer {
        let language: Lang
        let tier: OfflineTier
        /// "Download SraVaani (474 MB)" or "Use SraVaani" when it is already on this Mac.
        let label: String
    }

    private(set) var notice: Notice?

    func dismiss() { notice = nil }

    /// Changes the language and builds what the person is told. Safe to call for the language already set.
    func change(to lang: Lang, settings: AppSettings) {
        let previous = settings.data.language
        settings.data.language = lang.id
        notice = nil
        guard lang.id != previous else { return }
        notice = Self.notice(for: lang, settings: settings, previous: Languages.byId(previous))
        // Fetch what the new language needs now, instead of at the next launch.
        BackgroundModels.shared.start()
    }

    /// The person said yes to the offered model: it becomes the model for this language and downloads.
    func accept(_ offer: Offer, settings: AppSettings) {
        var tiers = settings.data.languageTiers ?? [:]
        tiers[offer.language.id] = offer.tier
        settings.data.languageTiers = tiers
        guard let package = OfflineCatalog.shared.package(offer.tier, language: offer.language.id) else { return }
        BackgroundModels.shared.noteWanted(package.id)
        let store = OfflineModelStore.shared
        if store.isInstalled(package) {
            notice = Notice(title: "\(offer.tier.title) for \(offer.language.name)", message: "Nativity will use \(offer.tier.title) for \(offer.language.name) from now on.")
        } else {
            store.download(package)
            notice = Notice(title: "Downloading \(offer.tier.title)", message: "\(offer.tier.title) for \(offer.language.name) is \(ByteFormat.megabytes(package.totalBytes)). You can dictate in \(offer.language.name) when it finishes, and Nativity reads it with the model you had until then if that is already on this Mac.")
        }
        BackgroundModels.shared.start()
    }

    // MARK: What the person is told

    /// Pure text, so it can be checked: the model Nativity uses and fetches for the language, and the better one on offer, if any.
    static func notice(for lang: Lang, settings: AppSettings, previous: Lang) -> Notice? {
        let catalog = OfflineCatalog.shared
        if lang.id == "en" {
            guard settings.data.provider == .offline, !CoreMLEnglishEngine.cohere.isInstalled else { return nil }
            return Notice(title: "English", message: "Nativity is downloading the English speech model (Cohere Nano, \(FeaturePack.cohere.approximateMB) MB). Until it arrives, \(settings.resolvedEnglishEngine == .apple ? "Apple's speech model" : "Parakeet") reads your English.")
        }
        guard settings.data.provider == .offline else { return nil }
        let tier = settings.offlineTier
        guard let package = catalog.package(tier, language: lang.id) else { return nil }
        let installed = OfflineModelStore.shared.isInstalled(package)
        let size = ByteFormat.megabytes(package.totalBytes)
        var lines: [String] = []
        var title = lang.name
        if !installed {
            if !NetworkStatus.shared.online {
                title = "No internet to get \(lang.name)"
                lines.append("The \(tier.title) model for \(lang.name) (\(size)) is not on this Mac yet. It will download when you are online. You can go back to \(previous.name) until then.")
            } else if catalog.effectiveTier(.quick, language: lang.id) != .quick {
                title = "Downloading \(tier.title) for \(lang.name)"
                lines.append("\(tier.title) (\(size)) is the model that reads \(lang.name). \(ModelAdvice.isExperimental(lang.id) ? "It is still early for this language, so expect mistakes. " : "")You can dictate when it finishes.")
            } else {
                title = "Downloading \(lang.name)"
                lines.append("Nativity is downloading the \(tier.title) model for \(lang.name) (\(size)). You can dictate when it finishes.")
            }
        }
        var offer: Offer?
        if let s = ModelAdvice.suggestion(for: lang.id, using: tier), let better = catalog.package(s.tier, language: lang.id) {
            let have = OfflineModelStore.shared.isInstalled(better)
            let gain = "about \(Int(s.bestError.rounded())) words wrong in 100, against \(Int(s.mineError.rounded())) for \(tier.title)"
            lines.append("\(s.tier.title) reads \(lang.name) more precisely in our tests (\(gain)). It is a \(ByteFormat.megabytes(better.totalBytes)) download and is not fetched unless you choose it.")
            offer = Offer(language: lang, tier: s.tier, label: have ? "Use \(s.tier.title)" : "Download \(s.tier.title) (\(ByteFormat.megabytes(better.totalBytes)))")
        }
        guard !lines.isEmpty else { return nil }
        return Notice(title: title, message: lines.joined(separator: "\n\n"), offer: offer)
    }
}
