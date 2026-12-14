import SwiftUI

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
        // `-sub offline|sarvam|chariot|elevenlabs` shows a page that Settings normally pushes, for checking it.
        if let i = CommandLine.arguments.firstIndex(of: "-sub"), i + 1 < CommandLine.arguments.count {
            switch CommandLine.arguments[i + 1] {
            case "offline": OfflineServicePage()
            case "sarvam": OnlineServicePage(provider: .sarvam)
            case "chariot": OnlineServicePage(provider: .chariot)
            case "elevenlabs": OnlineServicePage(provider: .elevenlabs)
            default: SettingsView.destination(page)
            }
        } else { SettingsView.destination(page) }
        #else
        SettingsView.destination(page)
        #endif
    }
}


#if os(macOS)
// MARK: - Mac: Theme, on the Appearance page

/// The six colour sets, with a live glow above them so a theme can be seen before choosing it.
struct MacThemeSection: View {
    @Environment(AppSettings.self) private var settings
    @State private var trace = VoiceTrace()

    var body: some View {
        NvSection(title: "Theme", footer: "Colours the voice bars in the dictation pill, the highlights and the icons.") {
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
#endif
