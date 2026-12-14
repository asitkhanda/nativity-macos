import SwiftUI

/// The pages Settings opens into.
enum SettingsPage: Hashable {
    case service, language, layout, appearance, theme, textSize, experimental, about, support, licences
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
            let all: [String: SettingsPage] = ["service": .service, "language": .language, "layout": .layout, "appearance": .appearance, "theme": .theme, "textsize": .textSize, "experimental": .experimental, "about": .about, "support": .support]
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
            Tile(page: .textSize, icon: .textSize, title: "Text size", value: TextSize.nearest(settings.data.fontSize).name),
            Tile(page: .experimental, icon: .experimental, title: "Experimental", value: settings.experimental.anyOn ? "On" : "Off"),
            Tile(page: .about, icon: .about, title: "About", value: "\(AppInfo.version) (\(AppInfo.build))"),
            // In-app purchases only work in the App Store build; the Homebrew build links to the web page from About instead.
            Tile(page: .support, icon: .support, title: "Support the app", value: "Say thanks"),
        ].filter { tile in
            #if os(macOS)
            // A Mac has no thumb to keep Clear away from, so Layout is not offered there. The Mac's only visual is the pill, so the
            // glow Theme is not offered as a tile either, and Text size only applied to the Transcribe screen, which the Mac no longer has.
            if tile.page == .theme { return false }
            if tile.page == .textSize { return false }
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
            let all: [String: SettingsPage] = ["dictation": .dictation, "service": .service, "language": .language, "appearance": .appearance, "theme": .theme, "textsize": .textSize, "experimental": .experimental, "about": .about, "support": .support, "licences": .licences]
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
