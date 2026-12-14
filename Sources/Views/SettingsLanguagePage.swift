import SwiftUI

// MARK: - Language

/// Every language, with the online services that support it. Languages the current service cannot do are shown but not chosen.
struct LanguagePage: View {
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var notice: SwitchNotice?

    /// What to tell someone who switched to a language whose offline model is not on the phone.
    struct SwitchNotice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        /// Set when there is no internet to fetch the model: the language to go back to.
        let revertTo: String?
        let package: OfflinePackage
    }

    var body: some View {
        let provider = settings.data.provider ?? .sarvam
        languageList(provider)
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }), presenting: notice) { n in
            if let back = n.revertTo {
                Button("Go back to \(Languages.byId(back).name)") {
                    OfflineModelStore.shared.cancel(n.package)
                    settings.data.language = back
                }
                Button("Keep \(settings.language.name)", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { n in
            Text(n.message)
        }
    }

    @ViewBuilder private func languageList(_ provider: Provider) -> some View {
        #if os(macOS)
        NvPage(title: "Language") {
            NvSearchBar(text: $query, prompt: "Search \(Languages.all.count) languages")
            LazyVStack(spacing: 2) {
                ForEach(Languages.all.filter(matches)) { lang in
                    let usable = lang.supports(provider)
                    let chosen = settings.data.language == lang.id
                    Button { choose(lang) } label: {
                        NvListRow(height: 52) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(lang.native).font(.nv(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                                    if lang.name != lang.native { Text(lang.name).font(.nv(size: 13)).foregroundStyle(Color.nvMuted) }
                                }
                                Text(support(lang)).font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                            }
                            Spacer(minLength: 12)
                            if chosen {
                                Image(systemName: "checkmark").font(.nv(size: 14, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                            } else if !usable {
                                NvChip(label: lang.sarvam == nil ? "Offline only" : "Needs Sarvam", color: .nvMuted)
                            }
                        }
                        .background(chosen ? Color.nvTint.opacity(0.7) : Color.clear, in: .rect(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(!usable)
                    .opacity(usable ? 1 : 0.5)
                }
            }
        }
        #else
        PlatformList {
            ForEach(Languages.all.filter(matches)) { lang in
                let usable = lang.supports(provider)
                Button {
                    choose(lang)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(lang.native).font(.nv(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                                if lang.name != lang.native { Text(lang.name).font(.nv(size: 14)).foregroundStyle(Color.nvMuted) }
                            }
                            Text(support(lang)).font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                        }
                        Spacer()
                        if settings.data.language == lang.id {
                            Image(systemName: "checkmark").font(.nv(size: 16, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                        } else if !usable {
                            Text(lang.sarvam == nil ? "Offline only" : "Needs Sarvam").font(.nv(size: 12, weight: .medium)).foregroundStyle(Color.nvMuted)
                        }
                    }
                    .contentShape(.rect)
                }
                .disabled(!usable)
                .opacity(usable ? 1 : 0.5)
            }
        }
        .searchableAlways(text: $query, prompt: "Search \(Languages.all.count) languages")
        .settingsListStyle()
        .macPage("Language")
        #endif
    }

    /// Switches language. With Offline listening, a language whose model is not on the phone is not left to fail later: the
    /// person is told at once, the download starts (it waits for a connection if there is none), and with no internet they can
    /// go back to the language that works.
    private func choose(_ lang: Lang) {
        let previous = settings.data.language
        settings.data.language = lang.id
        guard settings.data.provider == .offline, lang.id != previous,
              let package = settings.offlinePackage, !OfflineModelStore.shared.isInstalled(package) else { return }
        let store = OfflineModelStore.shared
        let size = ByteFormat.megabytes(package.totalBytes)
        let tier = settings.offlineTier.title
        let hint = ModelAdvice.switchHint(to: lang, using: settings.offlineTier).map { "\n\n" + $0 } ?? ""
        let network = NetworkStatus.shared
        store.download(package)
        if !network.online {
            notice = SwitchNotice(
                title: "No internet to get \(lang.name)",
                message: "The \(tier) model for \(lang.name) (\(size)) is not on this \(Platform.device) yet, and there is no connection to download it. You can go back to \(Languages.byId(previous).name), or keep \(lang.name) and the download will start when you are back online.\n\nTip: \"Download all\" on the Offline page keeps every language on the \(Platform.device), so you can switch without internet." + hint,
                revertTo: previous, package: package)
        } else if network.metered && !store.allowsCellular {
            notice = SwitchNotice(
                title: "\(lang.name) is not on this \(Platform.device) yet",
                message: "The \(tier) model for \(lang.name) is \(size). Downloads over mobile data are off, so it will download when you are on Wi-Fi. To get it now, turn on \"Download over mobile data\" on the Offline page." + hint,
                revertTo: nil, package: package)
        } else {
            notice = SwitchNotice(
                title: "Downloading \(lang.name)",
                message: "The \(tier) model for \(lang.name) (\(size)) is not on this \(Platform.device) yet, so it is downloading now. You can start listening when it finishes." + hint,
                revertTo: nil, package: package)
        }
    }

    private func matches(_ l: Lang) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || l.name.localizedCaseInsensitiveContains(q) || l.native.contains(q)
    }

    /// Where a language works, in plain words: "Supported in Sarvam, Chariot and Offline". Offline covers every language with
    /// the Accurate model; where the Quick model has no version, that is said, so nobody downloads Quick expecting it to work.
    private func support(_ l: Lang) -> String {
        // Languages outside the first 22 are read only by the offline SraVaani model.
        guard l.sarvam != nil else { return ModelAdvice.isExperimental(l.id) ? "Offline only · experimental" : "Offline only" }
        var names = ["Sarvam"]
        if l.chariot != nil { names.append("Chariot") }
        names.append("Offline")
        let list = names.count == 2 ? names.joined(separator: " and ") : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return "Supported in " + list
    }
}
