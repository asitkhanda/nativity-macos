import SwiftUI

/// The pages Settings opens into.
enum SettingsPage: Hashable {
    case service, language, layout, appearance, theme, visualizer, textSize, experimental, about, support, licences
    #if os(macOS)
    case dictation
    /// A page to open when Settings next appears, set by whatever sent the person here.
    nonisolated(unsafe) static var pending: SettingsPage?
    #endif
}

/// The text sizes offered, named the way clothing sizes are, each mapped to a point size for the transcript.
enum TextSize: CaseIterable, Identifiable {
    case xs, s, m, l, xl, xxl
    var id: Self { self }
    var points: Double {
        switch self {
        case .xs: 20
        case .s: 26
        case .m: 32
        case .l: 38
        case .xl: 46
        case .xxl: 56
        }
    }
    var label: String {
        switch self {
        case .xs: "XS"
        case .s: "S"
        case .m: "M"
        case .l: "L"
        case .xl: "XL"
        case .xxl: "XXL"
        }
    }
    var name: String {
        switch self {
        case .xs: "Extra small"
        case .s: "Small"
        case .m: "Medium"
        case .l: "Large"
        case .xl: "Extra large"
        case .xxl: "Largest"
        }
    }
    /// The size closest to a saved point size, so sizes chosen with the old slider still show sensibly.
    static func nearest(_ points: Double) -> TextSize {
        allCases.min { abs($0.points - points) < abs($1.points - points) } ?? .m
    }
}

// MARK: - The grid

/// Settings: six glass tiles, each opening its own page. A tile shows its icon at the top and its name and current value at
/// the bottom, so every setting can be read at a glance.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var scheme
    @State private var versionTaps = 0
    #if DEBUG
    @State private var snapPage: SettingsPage?
    #endif
    private let diagnostics = Diagnostics.shared

    var body: some View {
        #if os(macOS)
        macBody
        #else
        gridBody
        #endif
    }

    @ViewBuilder private var gridBody: some View {
        // A plain grid, not a lazy one: the tiles are few, and lazily drawn glass tiles went missing below the first screenful.
        #if os(macOS)
        let perRow = 3
        #else
        let perRow = sizeClass == .regular ? 3 : 2
        #endif
        let rows = stride(from: 0, to: tiles.count, by: perRow).map { Array(tiles[$0..<min($0 + perRow, tiles.count)]) }
        ScrollView {
            VStack(spacing: 28) {
                NvGlassContainer(spacing: 14) {
                    Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                        ForEach(rows.indices, id: \.self) { r in
                            GridRow {
                                ForEach(rows[r], id: \.page) { tile in
                                    NavigationLink { destination(tile.page) } label: { SettingsTile(icon: tile.icon, title: tile.title, value: tile.value) }
                                        .buttonStyle(KubaiPressStyle())
                                }
                                // A short last row keeps its tiles the same width as the rest.
                                ForEach(0..<(perRow - rows[r].count), id: \.self) { _ in Color.clear }
                            }
                        }
                    }
                }
                footer
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            #if os(macOS)
            .frame(maxWidth: Platform.contentWidth)
            #else
            .frame(maxWidth: sizeClass == .regular ? 760 : .infinity)
            #endif
            .frame(maxWidth: .infinity)
        }
        .background(backdrop)
        #if DEBUG
        // `-page theme` opens that settings page straight away.
        .navigationDestination(item: $snapPage) { destination($0) }
        .onAppear {
            let a = CommandLine.arguments
            guard let i = a.firstIndex(of: "-page"), i + 1 < a.count else { return }
            let all: [String: SettingsPage] = ["service": .service, "language": .language, "layout": .layout, "appearance": .appearance, "theme": .theme, "visualizer": .visualizer, "textsize": .textSize, "experimental": .experimental, "about": .about, "support": .support]
            snapPage = all[a[i + 1]]
        }
        #endif
        .navigationTitle("Settings")
        .largeNavTitle()
    }

    @ViewBuilder private func destination(_ page: SettingsPage) -> some View { Self.destination(page) }

    @ViewBuilder static func destination(_ page: SettingsPage) -> some View {
        switch page {
        case .service: ServicePage()
        case .language: LanguagePage()
        case .layout: LayoutPage()
        case .appearance: AppearancePage()
        case .theme: ThemePage()
        case .visualizer: VisualizerPage()
        case .textSize: TextSizePage()
        case .experimental: ExperimentalPage()
        case .about: AboutPage()
        case .support: SupportPage()
        case .licences: LicensesPage()
        #if os(macOS)
        case .dictation: DictationSettingsPage()
        #endif
        }
    }

    struct Tile { let page: SettingsPage; let icon: KubaiIcon; let title: String; let value: String }

    private var tiles: [Tile] { Self.tiles(settings) }

    static func tiles(_ settings: AppSettings) -> [Tile] {
        [
            Tile(page: .service, icon: .service, title: "Service", value: serviceValue(settings)),
            Tile(page: .language, icon: .language, title: "Language", value: settings.language.native),
            Tile(page: .dictation, icon: .mic, title: "Dictation", value: settings.dictation.enabled ? "\(settings.dictation.triggerShort) · \(settings.dictation.mode == .hold ? "hold" : "toggle")" : "Off"),
            Tile(page: .layout, icon: .layout, title: "Layout", value: settings.data.hand == .right ? "Right hand" : "Left hand"),
            Tile(page: .appearance, icon: .appearance, title: "Appearance", value: settings.data.appearance.rawValue.capitalized),
            Tile(page: .theme, icon: .theme, title: "Theme", value: settings.theme.name),
            Tile(page: .visualizer, icon: .visualizer, title: "Visualizer", value: settings.visualizer.name),
            Tile(page: .textSize, icon: .textSize, title: "Text size", value: TextSize.nearest(settings.data.fontSize).name),
            Tile(page: .experimental, icon: .experimental, title: "Experimental", value: settings.experimental.anyOn ? "On" : "Off"),
            Tile(page: .about, icon: .about, title: "About", value: "\(AppInfo.version) (\(AppInfo.build))"),
            // In-app purchases only work in the App Store build; the Homebrew build links to the web page from About instead.
            Tile(page: .support, icon: .support, title: "Support the app", value: "Say thanks"),
        ].filter { tile in
            #if os(macOS)
            // A Mac has no thumb to keep Clear away from, so Layout is not offered there. The Mac's only visual is the pill, so the
            // glow Visualizer and its colour Theme are not offered either, and Text size only matters once Transcribe is switched on.
            if tile.page == .visualizer || tile.page == .theme { return false }
            if tile.page == .textSize, !settings.experimental.showsTranscribe { return false }
            #if NATIVITY_DIRECT
            return tile.page != .support && tile.page != .layout
            #else
            return tile.page != .layout
            #endif
            #else
            return true
            #endif
        }
    }

    #if os(macOS)
    // MARK: Mac layout

    @State private var selection: SettingsPage = .service

    /// On a Mac, Settings is a sidebar of the pages with the chosen page beside it, as in System Settings, instead of tiles
    /// that push one page at a time.
    private var macBody: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tiles, id: \.page) { sidebarRow($0) }
                Spacer(minLength: 12)
                macFooter
            }
            .padding(12).padding(.top, 10)
            .frame(width: 244)
            .frame(maxHeight: .infinity)
            .background(Color.nvSurface)
            Rectangle().fill(Color.nvLine).frame(width: 1)
            destination(selection)
                .id(selection)
                .padding(.top, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.nvBg.ignoresSafeArea())
        .onAppear {
            if let page = SettingsPage.pending { selection = page; SettingsPage.pending = nil }
        }
        #if DEBUG
        .onAppear {
            let a = CommandLine.arguments
            guard let i = a.firstIndex(of: "-page"), i + 1 < a.count else { return }
            let all: [String: SettingsPage] = ["dictation": .dictation, "service": .service, "language": .language, "appearance": .appearance, "theme": .theme, "visualizer": .visualizer, "textsize": .textSize, "experimental": .experimental, "about": .about, "support": .support, "licences": .licences]
            if let page = all[a[i + 1]] { selection = page }
        }
        #endif
    }

    private func sidebarRow(_ tile: Tile) -> some View {
        let on = selection == tile.page
        return Button { selection = tile.page } label: {
            HStack(spacing: 10) {
                KIcon(icon: tile.icon, size: 30, active: on)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tile.title).font(.nv(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(tile.value).font(.nv(size: 12)).foregroundStyle(Color.nvMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Color.nvTint : Color.clear, in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(KubaiPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var macFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Open-source licences") { selection = .licences }
            Link("Privacy policy", destination: URL(string: "https://speaknativity.com/privacy-policy")!)
            Link("Support", destination: URL(string: "https://speaknativity.com/support")!)
            Text("\(AppInfo.name) \(AppInfo.version)").font(.footnote).foregroundStyle(Color.nvMuted)
                .onTapGesture {
                    versionTaps += 1
                    if versionTaps >= 5 { versionTaps = 0; diagnostics.enabled.toggle() }
                }
        }
        .buttonStyle(.plain)
        .font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
        .padding(.horizontal, 10).padding(.bottom, 4)
    }
    #endif

    static func serviceValue(_ settings: AppSettings) -> String {
        switch settings.data.provider {
        case .offline: "Offline · \(settings.offlineTier.title)"
        case .some(let p): p.name
        case nil: "Not set"
        }
    }

    /// A faint wash of the theme's colour behind the tiles, so the glass has something to catch.
    private var backdrop: some View {
        ZStack {
            Color.groupedBackground
            RadialGradient(colors: [settings.theme.base.color(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [settings.theme.accents[3].color(0.12), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }

    private var footer: some View {
        VStack(spacing: 12) {
            if diagnostics.enabled {
                HStack(spacing: 12) {
                    Button("Copy diagnostics") { Platform.copy(diagnostics.report) }
                    Button("Clear", role: .destructive) { diagnostics.clear() }
                }
                .nvSystemGlassButton()
                Text("Timing of offline reading, kept only on this \(Platform.device). Tap the version number five times to switch this off.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 20) {
                Link("Privacy policy", destination: URL(string: "https://speaknativity.com/privacy-policy")!)
                Link("Support", destination: URL(string: "https://speaknativity.com/support")!)
                NavigationLink("Licences") { LicensesPage() }
            }
            .font(.subheadline)
            Text("\(AppInfo.name) \(AppInfo.version)")
                .font(.footnote).foregroundStyle(.secondary)
                .contentShape(.rect)
                .onTapGesture {
                    versionTaps += 1
                    if versionTaps >= 5 { versionTaps = 0; diagnostics.enabled.toggle() }
                }
        }
    }
}

/// One glass tile: the icon at the top left, the name and the current value at the bottom left. A little taller than wide.
private struct SettingsTile: View {
    let icon: KubaiIcon
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KIcon(icon: icon, size: 48)
                .frame(width: 48, height: 48, alignment: .topLeading)
                .padding(.leading, -4)
            Spacer(minLength: 12)
            Text(title)
                .font(.nv(size: 17, weight: .semibold))
                .foregroundStyle(Color.nvInk)
            Text(value)
                .font(.nv(size: 14))
                .foregroundStyle(Color.nvMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aspectRatio(0.86, contentMode: .fit)
        .contentShape(.rect(cornerRadius: 28))
        .nvGlassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(title) settings")
    }
}

// MARK: - Service

/// Online services, the offline model, and how English words in mixed speech are written. A service's own options appear only
/// where that service has them.
private struct ServicePage: View {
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

// MARK: - Language

/// Every language, with the online services that support it. Languages the current service cannot do are shown but not chosen.
private struct LanguagePage: View {
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var notice: SwitchNotice?

    /// What to tell someone who switched to a language whose offline model is not on the phone.
    private struct SwitchNotice: Identifiable {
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

// MARK: - Layout, appearance, text size

private struct LayoutPage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
Group {
                Picker("Hand", selection: $settings.data.hand) {
                    Text("Right hand").tag(Hand.right)
                    Text("Left hand").tag(Hand.left)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }.glassRows()
} footer: {
                Text("Clear sits on the side away from your thumb, so you don't hit it by accident. On a tablet held sideways, the mic panel moves to this side.")
            }
        }
        .settingsListStyle()
        .macPage("Layout")
    }
}

private struct AppearancePage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        #if os(macOS)
        NvPage(title: "Appearance") {
            NvSection(title: "Mode", footer: "System follows your Mac's light or dark setting.") {
                ForEach(Array([(Appearance.system, "System", "circle.lefthalf.filled"), (.light, "Light", "sun.max"), (.dark, "Dark", "moon")].enumerated()), id: \.offset) { i, item in
                    if i > 0 { NvDivider() }
                    NvChoiceRow(symbol: item.2, title: item.1, selected: settings.data.appearance == item.0) { settings.data.appearance = item.0 }
                }
            }
            MacThemeSection()
            MacVisualizerSection()
        }
        #else
        Form {
            Picker("Appearance", selection: $settings.data.appearance) {
                Text("System").tag(Appearance.system)
                Text("Light").tag(Appearance.light)
                Text("Dark").tag(Appearance.dark)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .settingsListStyle()
        .macPage("Appearance")
        #endif
    }
}

private struct TextSizePage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let lang = settings.language
        let current = TextSize.nearest(settings.data.fontSize)
        Form {
            Section {
Group {
                Text(Languages.sample[lang.id] ?? lang.native)
                    .font(.nv(size: current.points, weight: .semibold))
                    .foregroundStyle(Color.nvAccentText)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .padding(.vertical, 6)
                    .animation(.smooth, value: current)
            }.glassRows()
} header: { Text("Preview").nvHeader() }

            Section {
Group {
                ForEach(TextSize.allCases) { size in
                    Button {
                        settings.data.fontSize = size.points
                    } label: {
                        HStack {
                            Text(size.label).font(.nv(size: 15, weight: .bold)).frame(width: 44, alignment: .leading)
                            Text(size.name)
                            Spacer()
                            if size == current { Image(systemName: "checkmark").foregroundStyle(Color.nvAccentText) }
                        }
                        .foregroundStyle(Color.nvInk)
                        .contentShape(.rect)
                    }
                }
            }.glassRows()
}
        }
        .settingsListStyle()
        .macPage("Text size")
    }
}

// MARK: - Theme

/// The colour sets, with a live glow above them so a theme can be seen before leaving the page.
private struct ThemePage: View {
    @Environment(AppSettings.self) private var settings
    @State private var trace = VoiceTrace()

    var body: some View {
        Form {
            Section {
Group {
                StageGlow(p: 1, trace: trace, theme: settings.theme, simulate: true, glowH: 150, oy: 128)
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 22))
                    .listRowInsets(EdgeInsets())
                    .animation(.smooth, value: settings.theme)
            }.glassRows()
}

            Section {
Group {
                ForEach(GlowTheme.allCases) { theme in
                    Button {
                        withAnimation(.smooth) { settings.data.theme = theme }
                    } label: {
                        HStack(spacing: 14) {
                            HStack(spacing: -6) {
                                ForEach(Array(([theme.base] + theme.accents).enumerated()), id: \.offset) { _, c in
                                    Circle().fill(c.color()).frame(width: 22, height: 22)
                                        .overlay(Circle().strokeBorder(Color.platformBackground, lineWidth: 2))
                                }
                            }
                            Text(theme.name).foregroundStyle(Color.nvInk)
                            Spacer()
                            if settings.theme == theme { Image(systemName: "checkmark").foregroundStyle(Color.nvAccentText) }
                        }
                    }
                    .contentShape(.rect)
                    .accessibilityLabel(theme.name)
                    .accessibilityAddTraits(settings.theme == theme ? .isSelected : [])
                }
            }.glassRows()
}
        }
        .settingsListStyle()
        .macPage("Theme")
    }
}

// MARK: - Visualizer

/// The two ways the voice can be drawn, each with a live preview so it can be seen before leaving the page.
private struct VisualizerPage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Form {
            Section {
Group {
                ForEach(Visualizer.allCases) { option in
                    Button {
                        withAnimation(.smooth) { settings.data.visualizer = option }
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(option.name).foregroundStyle(Color.nvInk)
                                Spacer()
                                if settings.visualizer == option { Image(systemName: "checkmark").foregroundStyle(Color.nvAccentText) }
                            }
                            preview(option)
                        }
                        .padding(.vertical, 6)
                        .contentShape(.rect)
                    }
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(settings.visualizer == option ? .isSelected : [])
                }
            }.glassRows()
} footer: {
                Text("Shown along the bottom of the screen while listening.")
            }
        }
        .settingsListStyle()
        .macPage("Visualizer")
    }

    @ViewBuilder
    private func preview(_ option: Visualizer) -> some View {
        Group {
            switch option {
            case .colorful:
                StageGlow(p: 1, trace: VoiceTrace(), theme: settings.theme, simulate: true, glowH: 120, oy: 98)
            case .thin:
                ThinGlow(level: { MicOrb.fakeVoice(Date.timeIntervalSinceReferenceDate) }, active: true, cornerRadius: 16)
            }
        }
        .frame(height: 120)
        .frame(maxWidth: .infinity)
        .background(Color.nvBg)
        .clipShape(.rect(cornerRadius: 16))
    }
}


// MARK: - Mac sidebar and detail

/// The pages of Settings as a plain list for the window's sidebar: one line each.
struct MacSettingsSidebar: View {
    @Environment(AppSettings.self) private var settings
    @Binding var selection: SettingsPage

    private func symbol(_ p: SettingsPage) -> String {
        switch p {
        case .service: "waveform"
        case .language: "globe"
        case .dictation: "keyboard"
        case .layout: "hand.point.up.left"
        case .appearance: "circle.lefthalf.filled"
        case .theme: "paintpalette"
        case .visualizer: "waveform.path"
        case .textSize: "textformat.size"
        case .experimental: "flask"
        case .about: "info.circle"
        case .support: "heart"
        case .licences: "doc.text"
        }
    }

    var body: some View {
        List {
            ForEach(SettingsView.tiles(settings), id: \.page) { tile in
                SidebarRow(title: tile.title, symbol: symbol(tile.page), selected: selection == tile.page) { selection = tile.page }
            }
            SidebarRow(title: "Licences", symbol: symbol(.licences), selected: selection == .licences) { selection = .licences }
        }
        .listStyle(.sidebar)
    }
}

/// One page of Settings, in its own navigation stack so pages it opens (a service's key, say) can go back.
struct MacSettingsDetail: View {
    let page: SettingsPage
    var body: some View {
        NavigationStack { content }
            .id(page)
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        // `-sub offline|sarvam|chariot|saved|saveddetail|mylanguage` shows a page that Settings normally pushes, for checking it.
        if let i = CommandLine.arguments.firstIndex(of: "-sub"), i + 1 < CommandLine.arguments.count {
            switch CommandLine.arguments[i + 1] {
            case "offline": OfflineServicePage()
            case "sarvam": OnlineServicePage(provider: .sarvam)
            case "chariot": OnlineServicePage(provider: .chariot)
            case "elevenlabs": OnlineServicePage(provider: .elevenlabs)
            case "saved": SavedList()
            case "saveddetail": SavedDetail(id: TranscriptStore.shared.all().first(where: { !$0.isMeeting })?.id ?? UUID())
            default: SettingsView.destination(page)
            }
        } else { SettingsView.destination(page) }
        #else
        SettingsView.destination(page)
        #endif
    }
}


#if os(macOS)
// MARK: - Mac: Theme and Visualizer, on the Appearance page

/// The six colour sets, with a live glow above them so a theme can be seen before choosing it.
private struct MacThemeSection: View {
    @Environment(AppSettings.self) private var settings
    @State private var trace = VoiceTrace()

    var body: some View {
        NvSection(title: "Theme", footer: "Colours the glow while you listen, the highlights and the icons.") {
            StageGlow(p: 1, trace: trace, theme: settings.theme, simulate: true, glowH: 110, oy: 92)
                .frame(height: 110).frame(maxWidth: .infinity)
                .background(Color.nvBg)
                .clipShape(.rect(cornerRadius: 10))
                .padding(12)
                .animation(.smooth, value: settings.theme)
            NvDivider(inset: 0)
            ForEach(Array(GlowTheme.allCases.enumerated()), id: \.element) { i, theme in
                if i > 0 { NvDivider(inset: 16) }
                Button { withAnimation(.smooth) { settings.data.theme = theme } } label: {
                    HStack(spacing: 14) {
                        HStack(spacing: -6) {
                            ForEach(Array(([theme.base] + theme.accents).enumerated()), id: \.offset) { _, c in
                                Circle().fill(c.color()).frame(width: 20, height: 20)
                                    .overlay(Circle().strokeBorder(Color.nvBg, lineWidth: 2))
                            }
                        }
                        Text(theme.name).font(.nv(size: 14, weight: .medium)).foregroundStyle(Color.nvInk)
                        Spacer(minLength: 12)
                        Image(systemName: settings.theme == theme ? "checkmark.circle.fill" : "circle")
                            .font(.nv(size: 18)).foregroundStyle(settings.theme == theme ? settings.accent : Color.nvLine)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.name)
                .accessibilityAddTraits(settings.theme == theme ? .isSelected : [])
            }
        }
    }
}

/// The two ways the voice can be drawn, each with a live preview.
private struct MacVisualizerSection: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NvSection(title: "Visualiser", footer: "How your voice is drawn while you listen and in the dictation pill.") {
            ForEach(Array(Visualizer.allCases.enumerated()), id: \.element) { i, option in
                if i > 0 { NvDivider(inset: 16) }
                Button { withAnimation(.smooth) { settings.data.visualizer = option } } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(option.name).font(.nv(size: 14, weight: .medium)).foregroundStyle(Color.nvInk)
                            Spacer()
                            Image(systemName: settings.visualizer == option ? "checkmark.circle.fill" : "circle")
                                .font(.nv(size: 18)).foregroundStyle(settings.visualizer == option ? settings.accent : Color.nvLine)
                        }
                        Group {
                            switch option {
                            case .colorful: StageGlow(p: 1, trace: VoiceTrace(), theme: settings.theme, simulate: true, glowH: 100, oy: 80)
                            case .thin: ThinGlow(level: { MicOrb.fakeVoice(Date.timeIntervalSinceReferenceDate) }, active: true, cornerRadius: 12)
                            }
                        }
                        .frame(height: 100).frame(maxWidth: .infinity)
                        .background(Color.nvBg)
                        .clipShape(.rect(cornerRadius: 10))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(settings.visualizer == option ? .isSelected : [])
            }
        }
    }
}
#endif
