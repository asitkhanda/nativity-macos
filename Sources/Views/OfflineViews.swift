import SwiftUI

private let ready = Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255)

/// The offline models, one card each. A card holds everything about its model: what it is, and (once chosen) its own download,
/// progress, ready state and delete. Nothing sits outside the cards, so adding more models only adds more cards.
struct OfflineModelContent: View {
    @Environment(AppSettings.self) private var settings
    private let store = OfflineModelStore.shared
    private let catalog = OfflineCatalog.shared

    var body: some View {
        let lang = settings.language
        VStack(alignment: .leading, spacing: 14) {
            #if os(macOS)
            KeepEverythingCard()
            #endif
            // Every model gets a card. One that does not read this language is shown dimmed and says so, so nobody takes a
            // missing model for a mistake in their settings.
            // The model in use comes first, then the others that read this language, then the ones that do not.
            ForEach(ordered(for: lang)) { tierCard($0, lang: lang) }
            if let hint = ModelAdvice.hint(for: settings.offlineTier, language: lang) {
                Label(hint, systemImage: "lightbulb")
                    .font(.system(size: 14)).foregroundStyle(Color.nvMuted)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func ordered(for lang: Lang) -> [OfflineTier] {
        let chosen = settings.offlineTier
        func rank(_ t: OfflineTier) -> Int { t == chosen ? 0 : (catalog.supports(t, language: lang.id) ? 1 : 2) }
        // Every model is listed. The ones that cannot read this language come last and are greyed out, so it is clear they exist.
        let all = OfflineTier.allCases
        return all.sorted { (rank($0), all.firstIndex(of: $0)!) < (rank($1), all.firstIndex(of: $1)!) }
    }

    // MARK: Card

    private func tierCard(_ tier: OfflineTier, lang: Lang) -> some View {
        let available = catalog.supports(tier, language: lang.id)
        let many = OfflineTier.allCases.filter { catalog.supports($0, language: lang.id) }.count > 1
        let selected = settings.offlineTier == tier
        let package = catalog.package(tier, language: lang.id)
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
                        Text(tier.title).font(.system(size: 20, weight: .bold)).foregroundStyle(Color.nvInk)
                        if recommended && available && many {
                            chip("Recommended", fg: Color.nvAccentText, bg: Color.nvTint)
                        }
                        if tier == .vaani && ModelAdvice.isExperimental(lang.id) {
                            chip("Experimental", fg: Color.nvInk, bg: Color.nvControl)
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22)).foregroundStyle(selected ? Color.accent600 : Color.nvLine)
                    }
                    if available {
                        Text([tagline, detail].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 15)).foregroundStyle(Color.nvMuted)
                        HStack(spacing: 8) {
                            Text("by \(tier.maker)").font(.system(size: 13)).foregroundStyle(Color.nvMuted.opacity(0.8))
                            Spacer()
                            statusLabel(state)
                        }
                    } else {
                        Text(lang.id == "en" ? "Doesn't read English" : "Doesn't read \(lang.name) yet").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.nvInk.opacity(0.75))
                        Text(coverage(tier)).font(.system(size: 15)).foregroundStyle(Color.nvMuted)
                        Text("by \(tier.maker)").font(.system(size: 13)).foregroundStyle(Color.nvMuted.opacity(0.8))
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!available)
            .sensoryFeedback(.selection, trigger: selected)

            if selected && available, let package {
                Divider().padding(.horizontal, 18)
                actions(package, state: state).padding(18)
            }
            if tier == .lite && selected && available {
                Divider().padding(.horizontal, 18)
                allLanguagesRow()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(selected ? Color.accent600 : .clear, lineWidth: 2))
        .opacity(available ? 1 : 0.8)
        .animation(.smooth(duration: 0.25), value: selected)
        .animation(.smooth(duration: 0.25), value: state)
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
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(fg)
            .padding(.horizontal, 9).padding(.vertical, 4).background(bg, in: .capsule)
    }

    /// A small status at the foot of every card, so each model's state can be seen without opening it.
    @ViewBuilder
    private func statusLabel(_ state: OfflineModelStore.State) -> some View {
        switch state {
        case .installed: Label("On this \(Platform.device)", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(ready)
        case .downloading(let p): Text("Downloading \(Int(p * 100))%").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText)
        case .verifying: Text("Checking…").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText)
        case .failed: Text("Download failed").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.nvDangerText)
        case .notInstalled: Text("Not downloaded").font(.system(size: 13)).foregroundStyle(Color.nvMuted)
        }
    }

    // MARK: This model's download controls (inside its card)

    @ViewBuilder
    private func actions(_ package: OfflinePackage, state: OfflineModelStore.State) -> some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 14) {
            switch state {
            case .notInstalled:
                NvButton(title: "Download · \(ByteFormat.megabytes(package.totalBytes))", kind: .tint) { store.download(package) }
                if Platform.hasMobileData {
                    Toggle("Download over mobile data", isOn: $store.allowsCellular)
                        .font(.system(size: 15)).tint(Color.accent600)
                }
            case .downloading(let p):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: p).tint(Color.accent600)
                    HStack {
                        Text("Downloading \(Int(p * 100))%").font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Button("Cancel") { store.cancel(package); settings.data.pendingProvider = nil }
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Color.nvMuted)
                    }
                    Text(settings.data.pendingProvider == .offline ? "Your current service keeps listening until this finishes." : "It keeps going if you leave the app.")
                        .font(.system(size: 14)).foregroundStyle(Color.nvMuted)
                }
            case .verifying:
                Label("Checking the download…", systemImage: "checkmark.shield").font(.system(size: 15, weight: .semibold))
            case .installed:
                HStack {
                    Label("Ready · works without internet", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(ready)
                    Spacer()
                    Button("Delete", role: .destructive) { store.delete(package); settings.offlineModelRemoved() }
                        .font(.system(size: 15, weight: .medium))
                }
            case .failed(let message):
                Text(message).font(.system(size: 15)).foregroundStyle(Color.nvDangerText)
                NvButton(title: "Try again", kind: .tint) { store.cancel(package); store.download(package) }
                if Platform.hasMobileData {
                    Toggle("Download over mobile data", isOn: $store.allowsCellular)
                        .font(.system(size: 15)).tint(Color.accent600)
                }
            }
        }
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
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(missing.isEmpty ? "No internet needed to switch." : "\(ready) of \(packages.count) on this \(Platform.device)")
                        .font(.system(size: 13)).foregroundStyle(Color.nvMuted)
                }
                Spacer(minLength: 8)
                if missing.isEmpty {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255))
                } else if busy {
                    ProgressView()
                } else {
                    Button { for p in missing { store.download(p) } } label: {
                        Text("Get · \(ByteFormat.megabytes(bytes))").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                            .padding(.horizontal, 12).padding(.vertical, 8).background(Color.nvTint, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
    }
}

/// The same choice, reached from Settings.
struct OfflineModelSettingsScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Works without internet once downloaded.")
                    .font(.system(size: 15)).foregroundStyle(Color.nvMuted)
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
                Text("Keep every language ready").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.nvInk)
                Text(detail).font(.system(size: 13)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
                if background.isWorking && background.total > 0 {
                    ProgressView(value: Double(background.installed), total: Double(background.total)).tint(Color.accent600).padding(.top, 4)
                }
            }
            Spacer(minLength: 8)
            if background.isComplete {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(ready)
            }
            Toggle("Keep every language ready", isOn: $background.enabled).labelsHidden().toggleStyle(.switch)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
    }

    private var detail: String {
        if !background.enabled { return "Off. English and your language are kept. Another language's model downloads when you switch to it." }
        if background.isComplete { return "Every model is on this Mac, so switching language needs no internet." }
        if let note = background.note { return note }
        return "Downloading the rest in the background, \(background.installed) of \(background.total) so far, \(ByteFormat.megabytes(background.bytesLeft)) to go."
    }
}
#endif
