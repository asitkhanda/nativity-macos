import Foundation

/// Keeps the models the person uses on the Mac, quietly: for English, Cohere Nano (speech) and the English dictation model (clean-up);
/// for another language, IndicConformer for that language (or the one model that reads it). Shruti, IndicConformer XL and SraVaani
/// are fetched only when the person picks them. With
/// "Keep every model" switched on it fetches every language's model as well, a couple at a time, so switching language later never
/// waits for a download. That is off by default, because all of them together are several gigabytes.
///
/// It is polite about it: it waits for a connection, backs off after a failure, stops when the disk is nearly full or Low Power Mode
/// is on, and never brings back a model the person deleted. If the person has turned on Experimental features, it also fetches the
/// packs those need (translation, speaker labels and the English summary model).
@MainActor @Observable
final class BackgroundModels {
    static let shared = BackgroundModels()

    /// Off by default: only English and the chosen language are fetched. Switched on in Settings, Offline models, to keep every
    /// language's model (several gigabytes) on this Mac.
    var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "models.keepAll")
            start()
        }
    }

    private(set) var installed = 0
    private(set) var total = 0
    private(set) var bytesLeft: Int64 = 0
    /// Why it is waiting, in plain words, when it is.
    private(set) var note: String?

    var isWorking: Bool { running && bytesLeft > 0 && note == nil }
    var isComplete: Bool { total > 0 && installed >= total }

    @ObservationIgnored private var running = false
    @ObservationIgnored private weak var settings: AppSettings?
    @ObservationIgnored private var failures: [String: (count: Int, retryAt: Date)] = [:]
    @ObservationIgnored private var seenFailed: Set<String> = []

    /// At most this many models download at once, so the first one is not slowed down and the connection stays usable.
    private static let parallel = 2
    /// Free space that is always left alone.
    private static let reserve: Int64 = 8_000_000_000

    private init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: "models.keepAll") == nil ? false : d.bool(forKey: "models.keepAll")
    }

    // MARK: Models the person removed themselves

    private var removed: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "models.removed") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "models.removed") }
    }
    func noteRemoved(_ id: String) { removed.insert(id) }
    func noteWanted(_ id: String) { removed.remove(id) }

    // MARK: Running

    /// Called once onboarding is done, and again at every launch: it only fetches what is missing.
    func attach(settings: AppSettings) {
        self.settings = settings
        // Cohere Nano became the default English model: every Mac moves over once, whatever it used before. It keeps reading with
        // Apple's model (or Parakeet) until Cohere has downloaded.
        if !UserDefaults.standard.bool(forKey: "english.movedToCohere") {
            UserDefaults.standard.set(true, forKey: "english.movedToCohere")
            // Apple's was the old default and Parakeet the way out of it; Cohere reads more accurately than either in our tests. Anyone
            // can pick theirs again under Settings › Voice typing › More settings › Speech and microphone.
            if settings.dictation.englishEngine != .cohere { settings.dictation.englishEngine = .cohere }
        }
        start()
        syncPacks()
        // The English dictation model is loaded now, so the first dictation is not slowed by it.
        if FeaturePack.writer.isInstalled { Task { await EnglishWriter.shared.warm() } }
    }

    func start() {
        guard !running, let settings, settings.data.onboarded else { return }
        running = true
        Task { await run() }
    }

    private func run() async {
        let store = OfflineModelStore.shared
        defer { running = false; refreshCounts() }
        while true {
            refreshCounts()
            let wanted = queue().filter { !store.isInstalled($0) && !removed.contains($0.id) }
            if wanted.isEmpty { note = nil; return }
            if !NetworkStatus.shared.online { note = "Waiting for a connection."; try? await Task.sleep(for: .seconds(20)); continue }
            if NetworkStatus.shared.metered { note = "Paused on a metered connection."; try? await Task.sleep(for: .seconds(30)); continue }
            if ProcessInfo.processInfo.isLowPowerModeEnabled { note = "Paused while Low Power Mode is on."; try? await Task.sleep(for: .seconds(60)); continue }
            note = nil

            var active = 0
            for pkg in wanted {
                switch store.state(pkg) {
                case .downloading, .verifying: active += 1
                case .failed: if seenFailed.insert(pkg.id).inserted { recordFailure(pkg.id) }
                default: break
                }
            }
            for pkg in wanted where active < Self.parallel {
                let state = store.state(pkg)
                guard state == .notInstalled || isFailedButDue(pkg, state) else { continue }
                if !hasRoom(for: pkg) { note = "Paused: not enough free space for the rest of the models."; break }
                seenFailed.remove(pkg.id)
                store.download(pkg, quietly: true)
                active += 1
            }
            // Everything left has given up: stop for now. The next launch tries again.
            if wanted.allSatisfy({ (failures[$0.id]?.count ?? 0) >= 4 }) { return }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func recordFailure(_ id: String) {
        let n = (failures[id]?.count ?? 0) + 1
        failures[id] = (n, Date().addingTimeInterval(Double(n) * 60))
    }

    private func isFailedButDue(_ pkg: OfflinePackage, _ state: OfflineModelStore.State) -> Bool {
        guard case .failed = state, let f = failures[pkg.id] else { return false }
        return f.count < 4 && f.retryAt <= Date()
    }

    private func hasRoom(for pkg: OfflinePackage) -> Bool {
        guard let free = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage else { return true }
        return free > Int64(Double(pkg.totalBytes) * 1.3) + Self.reserve
    }

    /// What to keep on this Mac. By default only what is used: English (most dictation on a Mac is in English) and the model for the
    /// chosen language. With "Keep every model" on, every model in the catalog.
    private func scope() -> [OfflinePackage] {
        let catalog = OfflineCatalog.shared
        if enabled { return catalog.everyPackage }
        var out: [OfflinePackage] = []
        // Both English speech models are packs (`syncPacks`); nothing English is fetched here.
        if let settings, settings.data.language != "en",
           let own = catalog.package(settings.offlineTier, language: settings.data.language), !out.contains(where: { $0.id == own.id }) {
            out.append(own)
        }
        return out
    }

    /// The person's own language first, then the small models for every language, then the two big multilingual ones, then the
    /// per-language IndicConformer models.
    private func queue() -> [OfflinePackage] {
        let mine = settings?.data.language
        return scope().enumerated().sorted { a, b in
            let ma = a.element.language == mine || a.element.language == nil, mb = b.element.language == mine || b.element.language == nil
            if ma != mb { return ma }
            return a.offset < b.offset
        }.map(\.element)
    }

    private func refreshCounts() {
        let store = OfflineModelStore.shared
        let all = scope()
        total = all.count
        installed = all.filter { store.isInstalled($0) }.count
        bytesLeft = all.filter { !store.isInstalled($0) }.reduce(0) { $0 + $1.totalBytes }
    }

    // MARK: Packs

    /// The packs every Mac gets: the English speech model (Cohere Nano) and the English dictation clean-up model (and Parakeet, for someone
    /// who chose it). They are fetched in the
    /// background on an unmetered connection, Cohere first, and never brought back once the person has removed them. Retried every minute
    /// until both are there.
    func syncPacks() {
        guard !packLoop else { return }
        packLoop = true
        Task { @MainActor [weak self] in
            defer { self?.packLoop = false }
            while let self {
                guard let settings = self.settings, settings.data.onboarded else { return }
                // Parakeet is fetched only for someone who chose it (and so does not count as "removed": choosing it is asking for it).
                let chosen: [FeaturePack] = settings.dictation.englishEngine == .parakeet ? [.parakeet] : []
                let wanted = Self.defaultPacks.filter { !$0.isInstalled && !self.removedPacks.contains($0.rawValue) } + chosen.filter { !$0.isInstalled }
                if wanted.isEmpty { return }
                if NetworkStatus.shared.online, !NetworkStatus.shared.metered, !ProcessInfo.processInfo.isLowPowerModeEnabled {
                    for pack in wanted {
                        if case .downloading = PackStore.shared.state(pack) { continue }
                        guard self.hasRoom(megabytes: pack.approximateMB) else { continue }
                        PackStore.shared.get(pack)
                    }
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    static let defaultPacks: [FeaturePack] = [.cohere, .writer]
    @ObservationIgnored private var packLoop = false

    private var removedPacks: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "packs.removed") ?? []) }
    func notePackRemoved(_ pack: FeaturePack) {
        UserDefaults.standard.set(Array(removedPacks.union([pack.rawValue])), forKey: "packs.removed")
    }
    func notePackWanted(_ pack: FeaturePack) {
        UserDefaults.standard.set(Array(removedPacks.subtracting([pack.rawValue])), forKey: "packs.removed")
    }

    private func hasRoom(megabytes: Int) -> Bool {
        let need = Int64(megabytes) * 1_300_000
        guard let free = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage else { return true }
        return free > need + Self.reserve
    }
}
