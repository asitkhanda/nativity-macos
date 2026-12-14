import SwiftUI

// MARK: - Layout, appearance, text size

struct LayoutPage: View {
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

struct AppearancePage: View {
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

struct TextSizePage: View {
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
struct ThemePage: View {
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
