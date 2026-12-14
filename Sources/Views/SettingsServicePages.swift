import SwiftUI

// MARK: - Service

/// Online services, the offline model, and how English words in mixed speech are written. A service's own options appear only
/// where that service has them.
struct ServicePage: View {
    @Environment(AppSettings.self) private var settings
    @State private var keyFor: Provider?
    private let store = OfflineModelStore.shared

    var body: some View {
        @Bindable var settings = settings
        #if os(macOS)
        NvPage(title: "Model") {
            NvSection(title: "On this \(Platform.device)", footer: "Free, and works without internet once downloaded. Each model shows how it compares for your language.") {
                PushLink { OfflineServicePage() } label: { macServiceRow(.offline) }
            }
            NvSection(title: "Bring your own online model", footer: "Use your own account with an online service. Your keys stay on this \(Platform.device).") {
                ForEach(Array([Provider.sarvam, .chariot, .elevenlabs].enumerated()), id: \.element) { i, p in
                    if i > 0 { NvDivider() }
                    // A service that does not read the chosen language is shown but cannot be opened, with the reason.
                    let reads = settings.language.supports(p)
                    PushLink { OnlineServicePage(provider: p) } label: { macServiceRow(p) }
                        .disabled(!reads)
                        .opacity(reads ? 1 : 0.55)
                }
            }
        }
        #else
        Form {
            // Offline comes first: it is what onboarding sets up, needs no account, and is free.
            Section {
Group {
                PushLink { OfflineServicePage() } label: { serviceRow(.offline) }
            }.glassRows()
} header: { Text("On this \(Platform.device)").nvHeader() } footer: {
                Text("Free, and works without internet once downloaded. Each model shows how it compares for your language.")
            }

            // Online services are your own account today. Paid plans can join this section later.
            Section {
Group {
                ForEach([Provider.sarvam, .chariot, .elevenlabs]) { p in
                    // A service that does not read the chosen language is shown but cannot be opened, with the reason.
                    let reads = settings.language.supports(p)
                    PushLink { OnlineServicePage(provider: p) } label: { serviceRow(p) }
                        .disabled(!reads)
                        .opacity(reads ? 1 : 0.6)
                }
            }.glassRows()
} header: { Text("Bring your own online model").nvHeader() } footer: {
                Text("Use your own account with an online service. Your keys stay on this \(Platform.device).")
            }
        }
        .settingsListStyle()
        .macPage("Service")
        #endif
    }

    #if os(macOS)
    private func macServiceRow(_ p: Provider) -> some View {
        let active = settings.data.provider == p
        return HStack(spacing: 12) {
            ProviderMark(provider: p, active: active, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.nv(size: 14, weight: .medium)).foregroundStyle(Color.nvInk)
                Text(status(p)).font(.nv(size: 12.5)).foregroundStyle(Color.nvMuted)
            }
            Spacer(minLength: 12)
            if active { NvChip(label: "Active", color: .accent600) }
            Image(systemName: "chevron.right").font(.nv(size: 11, weight: .semibold)).foregroundStyle(Color.nvMuted)
        }
        .padding(.horizontal, 16).padding(.vertical, Space.row)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
    #endif

    private func serviceRow(_ p: Provider) -> some View {
        let active = settings.data.provider == p
        return HStack(spacing: 14) {
            ProviderMark(provider: p, active: active, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.nv(size: 16, weight: .semibold))
                Text(status(p)).font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
            }
            Spacer()
            if active {
                Text("Active").font(.nv(size: 13, weight: .bold)).foregroundStyle(Color.nvAccentText)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(Color.nvTint, in: .capsule)
            }
        }
    }

    private func status(_ p: Provider) -> String {
        if p == .offline {
            if settings.isReady(p) { return "\(settings.offlineTier.title) · Ready" }
            if settings.data.pendingProvider == .offline, let package = settings.offlinePackage, case .downloading(let progress) = store.state(package) {
                return "Downloading \(Int(progress * 100))% · switches when ready"
            }
            return "Not downloaded"
        }
        if !settings.language.supports(p) { return "Doesn't read \(settings.language.name) yet" }
        return settings.hasKey(p) ? "Connected · \(p.count) languages" : "No key · \(p.count) languages"
    }
}

/// One online service: use it, its key, and its own options (speed or accuracy only where the service offers it).
struct OnlineServicePage: View {
    @Environment(AppSettings.self) private var settings
    let provider: Provider
    @State private var editingKey = false

    var body: some View {
        @Bindable var settings = settings
        let active = settings.data.provider == provider
        #if os(macOS)
        NvPage(title: provider.name) {
            NvSection(title: "API key") {
                Button { editingKey = true } label: {
                    NvLinkRow(symbol: "key", title: settings.hasKey(provider) ? "Change key" : "Add key", value: settings.hasKey(provider) ? "Saved" : "Not added")
                }
                .buttonStyle(.plain)
            }
            // Both online services can write English words in the language's script or in English letters.
            NvSection(title: "English words in mixed speech", footer: "How \(provider.name) writes English words when you mix them into your language. Each service keeps its own choice.") {
                NvChoiceRow(title: "In native script", selected: settings.style(for: provider) == .native) { settings.setStyle(.native, for: provider) }
                NvDivider(inset: 16)
                NvChoiceRow(title: "In English letters", selected: settings.style(for: provider) == .codemix) { settings.setStyle(.codemix, for: provider) }
            }
            if provider == .chariot {
                NvSection(title: "Speed or accuracy") {
                    NvChoiceRow(title: "Faster", selected: settings.data.speed == .balanced) { settings.data.speed = .balanced }
                    NvDivider(inset: 16)
                    NvChoiceRow(title: "More accurate", selected: settings.data.speed == .high_accuracy) { settings.data.speed = .high_accuracy }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if active {
                    NvUseBar(text: "\(provider.name) is in use")
                } else {
                    if !settings.hasKey(provider) { Text("Add a key first to use \(provider.name).").font(.nv(size: 13)).foregroundStyle(Color.nvMuted) }
                    NvUseButton(title: "Use \(provider.name)") { use() }.disabled(!settings.hasKey(provider))
                }
            }
            .padding(.horizontal, Space.page).padding(.top, 8).padding(.bottom, 14)
            .frame(maxWidth: Space.column).frame(maxWidth: .infinity)
            .background(Color.nvBg.opacity(0.92))
        }
        .pushPage(isPresented: $editingKey) {
            KeyView(provider: provider, showProgress: false) { editingKey = false }
        }
        #else
        Form {
            Section {
Group {
                Button {
                    editingKey = true
                } label: {
                    LabeledContent(settings.hasKey(provider) ? "Change key" : "Add key") {
                        Text(settings.hasKey(provider) ? "Saved" : "Not added").foregroundStyle(Color.nvMuted)
                    }
                    .contentShape(.rect)
                }
            }.glassRows()
} header: { Text("API key").nvHeader() }

            // Both online services can write English words in the language's script or in English letters. The offline
            // models cannot be asked, so this lives on each service's own page.
            Section {
Group {
                Picker("English words", selection: Binding(get: { settings.style(for: provider) }, set: { settings.setStyle($0, for: provider) })) {
                    Text("In native script").tag(Style.native)
                    Text("In English letters").tag(Style.codemix)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }.glassRows()
} header: { Text("English words in mixed speech").nvHeader() } footer: {
                Text("How \(provider.name) writes English words when you mix them into your language. Each service keeps its own choice.")
            }

            if provider == .chariot {
                Section {
Group {
                    Picker("Speed or accuracy", selection: $settings.data.speed) {
                        Text("Faster").tag(Speed.balanced)
                        Text("More accurate").tag(Speed.high_accuracy)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }.glassRows()
} header: { Text("Speed or accuracy").nvHeader() }
            }
        }
        // Whether this service is the one in use sits at the foot of the page, as it does for Offline.
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if active {
                    Label("\(provider.name) is in use", systemImage: "checkmark.circle.fill")
                        .font(.nv(size: 16, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                        .frame(maxWidth: .infinity).frame(height: 56)
                        .nvGlassEffect(.regular, in: .capsule)
                } else {
                    if !settings.hasKey(provider) {
                        Text("Add a key first to use \(provider.name).").font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                    }
                    NvButton(title: "Use \(provider.name)") { use() }.disabled(!settings.hasKey(provider))
                }
            }
            .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 14).readableWidth(Platform.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .settingsListStyle()
        .macPage(provider.name)
        .pushPage(isPresented: $editingKey) {
            KeyView(provider: provider, showProgress: false) { editingKey = false }
        }
        #endif
    }

    /// Keeps the chosen language if the service supports it, otherwise falls back to Hindi.
    private func use() {
        let next = settings.language.supports(provider) ? settings.language.id : "hi"
        settings.choose(provider)
        settings.data.language = next
    }
}

/// Offline: use it, and download, update or remove the model. Choosing Offline before its model is ready keeps the current
/// service listening until the download finishes.
struct OfflineServicePage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let active = settings.data.provider == .offline
        let waiting = settings.data.pendingProvider == .offline
        #if os(macOS)
        NvPage(title: "Offline") {
            Text("A model is downloaded once and then works without internet. Each one shows how it compares for your language.")
                .font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.horizontal, 4)
            OfflineModelContent()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if active {
                    NvUseBar(text: "Offline is in use")
                } else if waiting {
                    NvUseBar(text: "Switches to Offline when the download finishes", symbol: "arrow.down.circle", tint: .nvMuted)
                } else {
                    NvUseButton(title: "Use Offline") { settings.chooseOffline() }
                }
            }
            .padding(.horizontal, Space.page).padding(.top, 8).padding(.bottom, 14)
            .frame(maxWidth: Space.column).frame(maxWidth: .infinity)
            .background(Color.nvBg.opacity(0.92))
        }
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("A model is downloaded once and then works without internet. Each one shows how it compares for your language.")
                    .font(.nv(size: 15)).foregroundStyle(Color.nvMuted)
                OfflineModelContent()
            }
            .padding(.horizontal, 28).padding(.vertical, 12).padding(.bottom, 70)
            .frame(maxWidth: Platform.contentWidth).frame(maxWidth: .infinity)
        }
        .nvSoftScrollEdge(for: .bottom)
        // Whether Offline is the service in use sits at the foot of the page, after the models, not above them where it
        // could be taken for one of the choices.
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if active {
                    Label("Offline is in use", systemImage: "checkmark.circle.fill")
                        .font(.nv(size: 16, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                        .frame(maxWidth: .infinity).frame(height: 56)
                        .nvGlassEffect(.regular, in: .capsule)
                } else if waiting {
                    Label("Switches to Offline when the download finishes", systemImage: "arrow.down.circle")
                        .font(.nv(size: 15)).foregroundStyle(Color.nvMuted)
                        .frame(maxWidth: .infinity).frame(minHeight: 56)
                        .nvGlassEffect(.regular, in: .capsule)
                } else {
                    NvButton(title: "Use Offline") { settings.chooseOffline() }
                }
            }
            .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 14).readableWidth(Platform.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .settingsListStyle()
        .macPage("Offline")
        #endif
    }
}
