import SwiftUI

private let ready = Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255)

/// Card sizes: roomy on the phone, tighter on the Mac to match the rest of its pages.
private enum Metrics {
    #if os(macOS)
    static let pad: CGFloat = 14, radius: CGFloat = 14, title: CGFloat = 16, body: CGFloat = 13, gap: CGFloat = 12
    #else
    static let pad: CGFloat = 18, radius: CGFloat = 22, title: CGFloat = 20, body: CGFloat = 15, gap: CGFloat = 14
    #endif
}

/// The offline models, one card each. A card holds everything about its model: what it is, and (once chosen) its own download,
/// progress, ready state and delete. Nothing sits outside the cards, so adding more models only adds more cards.
struct OfflineModelContent: View {
    @Environment(AppSettings.self) private var settings
    private let store = OfflineModelStore.shared
    private let catalog = OfflineCatalog.shared

    var body: some View {
        let lang = settings.language
        VStack(alignment: .leading, spacing: Metrics.gap) {
            #if os(macOS)
            KeepEverythingCard()
            #endif
            // Every model gets a card. One that does not read this language is shown dimmed and says so, so nobody takes a
            // missing model for a mistake in their settings.
            // The model in use comes first, then the others that read this language, then the ones that do not.
            #if os(macOS)
            // English is read by Cohere Nano, Apple's model or Parakeet, chosen by `dictation.englishEngine`, so those are the cards for it.
            // The other models are listed too, dimmed, so each can still be seen (and deleted) whatever language is chosen.
            if lang.id == "en" {
                englishCards
                ForEach(ordered(for: lang)) { tierCard($0, lang: lang) }
            } else {
                ForEach(ordered(for: lang)) { tierCard($0, lang: lang) }
                ForEach([EnglishModelChoice.cohere, .parakeet]) { englishOnlyCard($0, lang: lang) }
            }
            #else
            ForEach(ordered(for: lang)) { tierCard($0, lang: lang) }
            #endif
            if let hint = ModelAdvice.hint(for: settings.offlineTier, language: lang) {
                Label(hint, systemImage: "lightbulb")
                    .font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                    .padding(.horizontal, 4)
            }
        }
    }

    #if os(macOS)
    // MARK: English on the Mac

    private var englishCards: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            englishCard(.cohere)
            if DictationSettingsPage.hasAppleSpeech { englishCard(.apple) }
            englishCard(.parakeet)
        }
    }

    /// One English model as a card: the choice button on top and, for the chosen one that is not on this Mac yet, its download controls.
    private func englishCard(_ engine: EnglishModelChoice) -> some View {
        let selected = settings.dictation.englishEngine == engine
        let pack: FeaturePack = engine == .parakeet ? .parakeet : .cohere
        let packState = PackStore.shared.state(pack)
        let title = engine.name
        let detail: String = switch engine {
        case .cohere: "\(pack.approximateMB) MB · English · runs on the Neural Engine"
        case .apple: "No download · built into your Mac (macOS 26 or later)"
        case .parakeet: "\(pack.approximateMB) MB · English · runs on the Neural Engine"
        }
        let maker: String = switch engine {
        case .cohere: "Cohere Labs, Core ML by Whisper Notes"
        case .apple: "Apple"
        case .parakeet: "NVIDIA, Core ML by FluidInference"
        }
        let status: (text: String, color: Color) = switch engine {
        case .cohere, .parakeet:
            if pack.isInstalled { ("On this Mac", ready) }
            else if case .downloading(let f) = packState { ("Downloading \(Int(f * 100))%", Color.nvAccentText) }
            else if case .failed = packState { ("Download failed", Color.nvDangerText) }
            else { ("Not downloaded", Color.nvMuted) }
        case .apple: ("Nothing to download", ready)
        }
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                settings.dictation.englishEngine = engine
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(title).font(.nv(size: Metrics.title, weight: .bold)).foregroundStyle(Color.nvInk)
                        if engine == .cohere { chip("Recommended", fg: Color.nvAccentText, bg: Color.nvTint) }
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.nv(size: 22)).foregroundStyle(selected ? Color.accent600 : Color.nvLine)
                    }
                    Text(detail).font(.nv(size: Metrics.body)).foregroundStyle(Color.nvMuted)
                    HStack(spacing: 8) {
                        Text("by \(maker)").font(.nv(size: Metrics.body - 2)).foregroundStyle(Color.nvMuted.opacity(0.8))
                        Spacer()
                        Text(status.text).font(.nv(size: 13, weight: .semibold)).foregroundStyle(status.color)
                    }
                }
                .padding(Metrics.pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: selected)

            if !selected, engine != .apple { englishRemoval(pack) }
            if selected, engine != .apple, !pack.isInstalled {
                Divider().padding(.horizontal, Metrics.pad)
                VStack(alignment: .leading, spacing: 10) {
                    if case .downloading(let f) = packState {
                        ProgressView(value: f).tint(Color.accent600)
                        Button("Cancel") { PackStore.shared.cancel(pack) }.font(.nv(size: 15, weight: .medium)).foregroundStyle(Color.nvMuted)
                    } else {
                        downloadButton("Download · \(pack.approximateMB) MB") { BackgroundModels.shared.notePackWanted(pack); PackStore.shared.get(pack) }
                        Text("Until it arrives, \(engine == .cohere ? (DictationSettingsPage.hasAppleSpeech ? "Apple's model" : "Parakeet") : (CoreMLEnglishEngine.cohere.isInstalled ? "Cohere Nano" : "Apple's model")) reads your English.")
                            .font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                    }
                }
                .padding(Metrics.pad)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Metrics.radius)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).stroke(selected ? Color.accent600 : .clear, lineWidth: 2))
        .animation(.smooth(duration: 0.25), value: selected)
    }

    /// An English model's card when another language is chosen: dimmed, with what it is on this Mac and a way to delete it.
    private func englishOnlyCard(_ engine: EnglishModelChoice, lang: Lang) -> some View {
        let pack: FeaturePack = engine == .parakeet ? .parakeet : .cohere
        let maker = engine == .parakeet ? "NVIDIA, Core ML by FluidInference" : "Cohere Labs, Core ML by Whisper Notes"
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(engine.name).font(.nv(size: Metrics.title, weight: .bold)).foregroundStyle(Color.nvInk)
                Text("Doesn't read \(lang.name)").font(.nv(size: 15, weight: .medium)).foregroundStyle(Color.nvInk.opacity(0.75))
                Text("Reads English only · \(pack.approximateMB) MB").font(.nv(size: 15)).foregroundStyle(Color.nvMuted)
                Text("by \(maker)").font(.nv(size: 13)).foregroundStyle(Color.nvMuted.opacity(0.8))
            }
            .padding(Metrics.pad)
            .frame(maxWidth: .infinity, alignment: .leading)
            englishRemoval(pack)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Metrics.radius)
        .opacity(0.8)
    }

    /// The foot of an English model's card when it is installed and not the one in use: a button to delete it.
    @ViewBuilder private func englishRemoval(_ pack: FeaturePack) -> some View {
        if pack.isInstalled {
            Divider().padding(.horizontal, Metrics.pad)
            RemovalStrip(summary: "On this \(Platform.device)", bytes: Int64(pack.approximateMB) * 1_000_000, blocked: nil) {
                BackgroundModels.shared.notePackRemoved(pack)
                PackStore.shared.remove(pack)
            }
        }
    }
    #endif

    /// Whether a model reads the language here. English is read by the three English models (their own cards), never by these, even
    /// though the catalog lists English among the languages the multilingual ones know.
    private func reads(_ tier: OfflineTier, _ lang: Lang) -> Bool {
        lang.id != "en" && catalog.supports(tier, language: lang.id)
    }

    private func ordered(for lang: Lang) -> [OfflineTier] {
        let chosen = settings.offlineTier
        func rank(_ t: OfflineTier) -> Int { t == chosen ? 0 : (reads(t, lang) ? 1 : 2) }
        // Every model is listed. The ones that cannot read this language come last and are greyed out, so it is clear they exist.
        // English has no card of its own here: its models are the English cards (`englishCards`), whichever language is chosen.
        let all = OfflineTier.allCases.filter { $0 != .english }
        return all.sorted { (rank($0), all.firstIndex(of: $0)!) < (rank($1), all.firstIndex(of: $1)!) }
    }

    // MARK: Card

    private func tierCard(_ tier: OfflineTier, lang: Lang) -> some View {
        let available = reads(tier, lang)
        let many = OfflineTier.allCases.filter { reads($0, lang) }.count > 1
        let selected = settings.offlineTier == tier
        // Only for a language the model reads: for any other the catalog would hand back a different model's package (or none), and the
        // card would show that one's size and state.
        let package = available ? catalog.package(tier, language: lang.id) : nil
        let size = package?.totalBytes ?? 0
        let detail: String = {
            switch tier {
            case .accurate: "\(ByteFormat.megabytes(size)) · 22 languages"
            case .vaani: "\(ByteFormat.megabytes(size)) · 65 languages"
            default: "\(ByteFormat.megabytes(size)) for \(lang.name)"
            }
        }()
        let state = package.map { store.state($0) } ?? .notInstalled
        // How it compares with the other models for this language, worked out from sizes and our tests (not written per model).
        let tagline = ModelAdvice.badge(for: tier, language: lang.id)
        // The badge goes on the model that read this language best in our tests; the lightest where nothing was measured.
        let recommended = tier == (ModelAdvice.mostPrecise(lang.id) ?? .lite)
        // The card is one box. The top is the choice button; below it, for the chosen model, its own download controls and,
        // for Shruti, the "keep every language" option, each with its own buttons.
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                settings.data.offlineTier = tier
                settings.applyPendingIfReady()
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(tier.title).font(.nv(size: Metrics.title, weight: .bold)).foregroundStyle(Color.nvInk)
                        if recommended && available && many {
                            chip("Recommended", fg: Color.nvAccentText, bg: Color.nvTint)
                        }
                        if tier == .vaani && ModelAdvice.isExperimental(lang.id) {
                            chip("Experimental", fg: Color.nvInk, bg: Color.nvControl)
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.nv(size: 22)).foregroundStyle(selected ? Color.accent600 : Color.nvLine)
                    }
                    if available {
                        Text([tagline, detail].compactMap { $0 }.joined(separator: " · "))
                            .font(.nv(size: Metrics.body)).foregroundStyle(Color.nvMuted)
                        HStack(spacing: 8) {
                            Text("by \(tier.maker)").font(.nv(size: Metrics.body - 2)).foregroundStyle(Color.nvMuted.opacity(0.8))
                            Spacer()
                            statusLabel(state)
                        }
                    } else {
                        Text(lang.id == "en" ? "Doesn't read English" : "Doesn't read \(lang.name) yet").font(.nv(size: 15, weight: .medium)).foregroundStyle(Color.nvInk.opacity(0.75))
                        Text([coverage(tier), sizeNote(tier)].compactMap { $0 }.joined(separator: " · ")).font(.nv(size: 15)).foregroundStyle(Color.nvMuted)
                        Text("by \(tier.maker)").font(.nv(size: 13)).foregroundStyle(Color.nvMuted.opacity(0.8))
                    }
                }
                .padding(Metrics.pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!available)
            .sensoryFeedback(.selection, trigger: selected)

            if selected && available, let package {
                Divider().padding(.horizontal, Metrics.pad)
                actions(package, state: state).padding(Metrics.pad)
            }
            if tier == .lite && selected && available {
                Divider().padding(.horizontal, Metrics.pad)
                allLanguagesRow()
            }
            if !(selected && available) { tierRemoval(tier) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Metrics.radius)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).stroke(selected ? Color.accent600 : .clear, lineWidth: 2))
        .opacity(available ? 1 : 0.8)
        .animation(.smooth(duration: 0.25), value: selected)
        .animation(.smooth(duration: 0.25), value: state)
    }

    // MARK: Models that are not the one in use

    /// Every installed package of a model, across languages (Shruti and IndicConformer are one package per language).
    private func installedPackages(_ tier: OfflineTier) -> [OfflinePackage] {
        var seen = Set<String>()
        return Languages.all.compactMap { catalog.package(tier, language: $0.id) }
            .filter { $0.tier == tier && store.isInstalled($0) && seen.insert($0.id).inserted }
    }

    /// The foot of a card that is not the model in use: what of it is on this Mac, and a button to delete it.
    @ViewBuilder private func tierRemoval(_ tier: OfflineTier) -> some View {
        let packages = installedPackages(tier)
        if !packages.isEmpty {
            let names = packages.compactMap { $0.language }.map { Languages.byId($0).name }
            let what = names.isEmpty ? "On this \(Platform.device)" : (names.count <= 3 ? "On this \(Platform.device): \(names.joined(separator: ", "))" : "On this \(Platform.device): \(names.count) languages")
            let bytes = packages.reduce(Int64(0)) { $0 + $1.totalBytes }
            Divider().padding(.horizontal, Metrics.pad)
            RemovalStrip(summary: what, bytes: bytes, blocked: keepEverything ? "Turn off “Keep every language ready” to delete it." : nil) {
                for package in packages { store.delete(package) }
                settings.offlineModelRemoved()
            }
        }
    }

    private var keepEverything: Bool {
        #if os(macOS)
        BackgroundModels.shared.enabled
        #else
        false
        #endif
    }

    /// How big a model is, for the cards of models that do not read the chosen language: per language for the ones that are a package for
    /// each language (Shruti, IndicConformer), otherwise the one download.
    private func sizeNote(_ tier: OfflineTier) -> String? {
        var seen = Set<String>()
        let packages = Languages.all.compactMap { catalog.package(tier, language: $0.id) }.filter { $0.tier == tier && seen.insert($0.id).inserted }
        guard !packages.isEmpty else { return nil }
        if tier == .lite || tier == .quick {
            let average = packages.reduce(Int64(0)) { $0 + $1.totalBytes } / Int64(packages.count)
            return "\(ByteFormat.megabytes(average)) for each language"
        }
        return ByteFormat.megabytes(packages[0].totalBytes)
    }

    /// What a model does cover, for the cards of models that do not read the chosen language.
    private func coverage(_ tier: OfflineTier) -> String {
        switch tier {
        case .lite: "Reads 22 languages, one at a time"
        case .quick: "Reads 21 languages, one at a time"
        case .accurate: "Reads 22 languages"
        case .vaani: "Reads 65 languages, not Urdu or Kashmiri"
        case .english: "Reads English only"
        }
    }

    private func chip(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text).font(.nv(size: 12, weight: .semibold)).foregroundStyle(fg)
            .padding(.horizontal, 9).padding(.vertical, 4).background(bg, in: .capsule)
    }

    /// A small status at the foot of every card, so each model's state can be seen without opening it.
    @ViewBuilder
    private func statusLabel(_ state: OfflineModelStore.State) -> some View {
        switch state {
        case .installed: Label("On this \(Platform.device)", systemImage: "checkmark.circle.fill").font(.nv(size: 13, weight: .semibold)).foregroundStyle(ready)
        case .downloading(let p): Text("Downloading \(Int(p * 100))%").font(.nv(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText)
        case .verifying: Text("Checking…").font(.nv(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText)
        case .failed: Text("Download failed").font(.nv(size: 13, weight: .semibold)).foregroundStyle(Color.nvDangerText)
        case .notInstalled: Text("Not downloaded").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
        }
    }

    // MARK: This model's download controls (inside its card)

    @ViewBuilder
    private func actions(_ package: OfflinePackage, state: OfflineModelStore.State) -> some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 14) {
            switch state {
            case .notInstalled:
                downloadButton("Download · \(ByteFormat.megabytes(package.totalBytes))") { store.download(package) }
                if Platform.hasMobileData {
                    Toggle("Download over mobile data", isOn: $store.allowsCellular)
                        .font(.nv(size: 15)).tint(Color.accent600)
                }
            case .downloading(let p):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: p).tint(Color.accent600)
                    HStack {
                        Text("Downloading \(Int(p * 100))%").font(.nv(size: 15, weight: .semibold))
                        Spacer()
                        Button("Cancel") { store.cancel(package); settings.data.pendingProvider = nil }
                            .font(.nv(size: 15, weight: .medium)).foregroundStyle(Color.nvMuted)
                    }
                    Text(settings.data.pendingProvider == .offline ? "Your current service keeps listening until this finishes." : "It keeps going if you leave the app.")
                        .font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                }
            case .verifying:
                Label("Checking the download…", systemImage: "checkmark.shield").font(.nv(size: 15, weight: .semibold))
            case .installed:
                HStack {
                    Label("Ready · works without internet", systemImage: "checkmark.circle.fill")
                        .font(.nv(size: 15, weight: .semibold)).foregroundStyle(ready)
                    Spacer()
                    DeleteButton(size: 15) { store.delete(package); settings.offlineModelRemoved() }
                }
            case .failed(let message):
                Text(message).font(.nv(size: 15)).foregroundStyle(Color.nvDangerText)
                downloadButton("Try again") { store.cancel(package); store.download(package) }
                if Platform.hasMobileData {
                    Toggle("Download over mobile data", isOn: $store.allowsCellular)
                        .font(.nv(size: 15)).tint(Color.accent600)
                }
            }
        }
    }

    /// The download button: the phone's wide tinted button, the Mac's compact glass one.
    @ViewBuilder private func downloadButton(_ title: String, action: @escaping () -> Void) -> some View {
        #if os(macOS)
        Button(title, action: action).buttonStyle(.glass(.primary))
        #else
        NvButton(title: title, kind: .tint, action: action)
        #endif
    }

    // MARK: All languages (inside the Lite card)

    /// A secondary option inside the Lite card. Lite models are small, so every language can be kept on the phone and
    /// switching language later needs no internet.
    @ViewBuilder
    private func allLanguagesRow() -> some View {
        // Only real Shruti packages: a language Shruti cannot read would otherwise fall back to another model.
        let packages = Languages.all.compactMap { catalog.package(.lite, language: $0.id) }.filter { $0.tier == .lite }
        let ready = packages.filter { store.isInstalled($0) }.count
        let missing = packages.filter { !store.isInstalled($0) }
        // Busy means the other languages are downloading, not the one the person is choosing right now.
        let current = settings.offlinePackage?.id
        let busy = missing.contains { pkg in
            guard pkg.id != current, case .downloading = store.state(pkg) else { return false }
            return true
        }
        let bytes = missing.reduce(Int64(0)) { $0 + $1.totalBytes }
        if !packages.isEmpty {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(missing.isEmpty ? "All languages are here" : "Keep every language")
                        .font(.nv(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(missing.isEmpty ? "No internet needed to switch." : "\(ready) of \(packages.count) on this \(Platform.device)")
                        .font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                }
                Spacer(minLength: 8)
                if missing.isEmpty {
                    Image(systemName: "checkmark.circle.fill").font(.nv(size: 20)).foregroundStyle(Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255))
                } else if busy {
                    ProgressView()
                } else {
                    Button { for p in missing { store.download(p) } } label: {
                        Text("Get · \(ByteFormat.megabytes(bytes))").font(.nv(size: 14, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                            .padding(.horizontal, 12).padding(.vertical, 8).background(Color.nvTint, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Metrics.pad).padding(.vertical, 12)
        }
    }
}

/// "Delete" in the danger colour. The app's button styles tint every button with the accent colour, so this draws its own label.
private struct DeleteButton: View {
    let size: CGFloat
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("Delete").font(.nv(size: size, weight: .medium)).foregroundStyle(Color.nvDangerText)
        }
        .buttonStyle(.plain)
    }
}

/// A line at the foot of a model's card: what is on this device, and a Delete button that asks first.
private struct RemovalStrip: View {
    let summary: String
    let bytes: Int64
    /// Why it cannot be deleted right now, if it cannot.
    let blocked: String?
    let delete: () -> Void
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 12) {
            Label(summary, systemImage: "checkmark.circle.fill").font(.nv(size: 13, weight: .semibold)).foregroundStyle(ready)
            Spacer(minLength: 8)
            if let blocked {
                Text(blocked).font(.nv(size: 12)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.trailing)
            } else {
                DeleteButton(size: 14) { confirm = true }
            }
        }
        .padding(.horizontal, Metrics.pad).padding(.vertical, 12)
        .confirmationDialog("Delete this model?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete \(ByteFormat.megabytes(bytes))", role: .destructive, action: delete)
        } message: {
            Text("\(summary). Deleting frees \(ByteFormat.megabytes(bytes)). You can download it again whenever you want it.")
        }
    }
}

/// The same choice, reached from Settings.
struct OfflineModelSettingsScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Works without internet once downloaded.")
                    .font(.nv(size: 15)).foregroundStyle(Color.nvMuted)
                OfflineModelContent()
            }
            .padding(20)
            .readableWidth(Platform.contentWidth)
        }
        .background(Color.nvBg)
        .settingsListStyle()
        .macPage("Offline models")
    }
}


#if os(macOS)
/// The Mac keeps English and the chosen language. This lets people also keep every language's model (several gigabytes), and says how far along that is.
private struct KeepEverythingCard: View {
    @State private var background = BackgroundModels.shared

    var body: some View {
        @Bindable var background = background
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Keep every language ready").font(.nv(size: 14, weight: .semibold)).foregroundStyle(Color.nvInk)
                Text(detail).font(.nv(size: 12.5)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
                if background.isWorking && background.total > 0 {
                    ProgressView(value: Double(background.installed), total: Double(background.total)).tint(Color.accent600).padding(.top, 4)
                }
            }
            Spacer(minLength: 8)
            if background.isComplete {
                Image(systemName: "checkmark.circle.fill").font(.nv(size: 20)).foregroundStyle(ready)
            }
            Toggle("Keep every language ready", isOn: $background.enabled).labelsHidden().toggleStyle(.switch)
        }
        .padding(Metrics.pad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nvCard()
    }

    private var detail: String {
        if !background.enabled { return "Off. English and your language are kept. Another language's model downloads when you switch to it." }
        if background.isComplete { return "Every model is on this Mac, so switching language needs no internet." }
        if let note = background.note { return note }
        return "Downloading the rest in the background, \(background.installed) of \(background.total) so far, \(ByteFormat.megabytes(background.bytesLeft)) to go."
    }
}
#endif
