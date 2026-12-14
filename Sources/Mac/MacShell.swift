import SwiftUI

/// The Mac's window: one glass sidebar and the page beside it. Voice typing holds every dictation setting; Experimental holds the
/// features still being tested (and their settings); there is no separate Settings area to go into and come back out of.
struct MacShell: View {
    enum Page: Hashable {
        case voiceTyping, insights, model, language, appearance, experimental, about, licences, recent

        var title: String {
            switch self {
            case .voiceTyping: "Voice typing"
            case .insights: "Insights"
            case .model: "Model"
            case .language: "Language"
            case .appearance: "Appearance"
            case .experimental: "Experimental"
            case .about: "About"
            case .licences: "Licences"
            case .recent: "Recent"
            }
        }

        var symbol: String {
            switch self {
            case .voiceTyping: "mic"
            case .insights: "chart.bar"
            case .model: "ai.model"
            case .language: "globe"
            case .appearance: "circle.lefthalf.filled"
            case .experimental: "flask"
            case .about: "info.circle"
            case .licences: "doc.text"
            case .recent: "clock"
            }
        }

        /// The page a Settings page of the shared code maps to.
        init(_ settings: SettingsPage) {
            switch settings {
            case .service: self = .model
            case .language: self = .language
            case .appearance, .theme, .textSize, .layout: self = .appearance
            case .experimental: self = .experimental
            case .about, .support: self = .about
            case .licences: self = .licences
            default: self = .voiceTyping
            }
        }

        /// The shared Settings page behind a page, where there is one.
        var settingsPage: SettingsPage? {
            switch self {
            case .model: .service
            case .language: .language
            case .appearance: .appearance
            case .experimental: .experimental
            case .about: .about
            case .licences: .licences
            default: nil
            }
        }
    }

    @Environment(AppSettings.self) private var settings
    @State private var page: Page = .voiceTyping
    @State private var columns: NavigationSplitViewVisibility = .all
    /// Pages opened from the current page, newest last. Choosing anything in the sidebar starts afresh.
    @State private var stack: [AnyView] = []
    #if DEBUG
    @State private var menuPanel: FloatingPanel<AnyView>?
    #endif

    /// The rows of the sidebar, in order. Voice typing and Insights lead.
    private var rows: [Page] { Self.use + Self.setup }
    private static let use: [Page] = [.voiceTyping, .insights, .recent]
    private static let setup: [Page] = [.model, .language, .appearance, .experimental, .about]

    /// The sidebar does not resize: wide enough for every name on one line ("Experimental", "Meetings"), with room
    /// for a larger text size.
    static let sidebarWidth: CGFloat = 236

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar.navigationSplitViewColumnWidth(Self.sidebarWidth).toolbar(removing: .sidebarToggle)
        } detail: {
            // The page lives on its own rounded panel, floating a little way in from the window's edge, over the sidebar's tint.
            ZStack { detail }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.nvBg)
                .clipShape(.rect(cornerRadius: Space.panelRadius))
                .overlay(RoundedRectangle(cornerRadius: Space.panelRadius).strokeBorder(Color.nvPanelEdge, lineWidth: 1))
                .shadow(color: .black.opacity(0.07), radius: 3, y: 1)
                .padding(.top, Space.panelInset).padding(.bottom, Space.panelInset).padding(.trailing, Space.panelInset)
                // With the sidebar away the panel has the window's edge on its left, so it keeps the same margin as on its other sides.
                .padding(.leading, columns == .detailOnly ? Space.panelInset : 0)
                .animation(.smooth(duration: 0.25), value: columns)
                .ignoresSafeArea(.container, edges: .top)
                // The margin around the panel is the sidebar's colour, so the two read as one surface with the page raised on it.
                .background(Color.nvSidebar.ignoresSafeArea())
                // No title and no bar behind the toolbar: the page runs right up to the top, with the glass buttons floating over it.
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .navigationSplitViewStyle(.balanced)
        // The system's own sidebar button is taken out; ours (below) stays put beside the window buttons.
        .toolbar(removing: .sidebarToggle)
        .background(TitlebarSidebarButton(open: columns != .detailOnly) {
            withAnimation(.smooth(duration: 0.25)) { columns = columns == .detailOnly ? .all : .detailOnly }
        })
        .onChange(of: page) { stack = [] }
        // Switching a screen off while it is open sends you back to Voice typing.
        .onChange(of: rows) { _, rows in if !rows.contains(page) { page = .voiceTyping } }
        #if DEBUG
        .onAppear {
            // `-settings` and `-page dictation` open a page straight away, for checking it.
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "-page"), i + 1 < a.count {
                let all: [String: SettingsPage] = ["dictation": .dictation, "service": .service, "language": .language, "appearance": .appearance, "theme": .theme, "textsize": .textSize, "experimental": .experimental, "about": .about, "licences": .licences]
                if let p = all[a[i + 1]] { page = Page(p) }
                if a[i + 1] == "recent" { page = .recent }
                if a[i + 1] == "insights" { page = .insights }
            }
            // `-livetext` switches "Show words in the pill while I speak" on (use with `-scratch`).
            if a.contains("-livetext") { settings.dictation.liveText = true }
            // `-apple` reads English with Apple's speech model instead of Parakeet (use with `-scratch`).
            if a.contains("-apple") { settings.dictation.englishEngine = .apple }
            // `-cohere` reads English with Cohere Nano (needs its files; `NV_COHERE_DIR` points at a folder other than the default).
            if a.contains("-cohere") { settings.dictation.englishEngine = .cohere }
            // `-dictseed 300` fills the dictionary with test entries, to check a long list (use with `-scratch`).
            if let i = a.firstIndex(of: "-dictseed"), i + 1 < a.count, let n = Int(a[i + 1]) {
                settings.dictation.dictionary = (1...max(1, n)).map { DictionaryEntry(heard: "heard word \($0)", write: "Written\($0)") }
            }
            // `-sub offline` / `-sub sarvam` opens a page one level down, for checking it.
            if let i = a.firstIndex(of: "-sub"), i + 1 < a.count {
                let sub = a[i + 1]
                page = ["support": .about, "licences": .about, "whatsnew": .about, "dictionary": .voiceTyping, "typing": .voiceTyping, "pill": .voiceTyping, "speech": .voiceTyping, "privacy": .voiceTyping, "permissions": .voiceTyping][sub] ?? .model
                // After the page change has cleared the stack.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    switch sub {
                    case "offline": stack = [AnyView(OfflineServicePage())]
                    case "sarvam": stack = [AnyView(OnlineServicePage(provider: .sarvam))]
                    case "support": stack = [AnyView(SupportPage())]
                    case "dictionary": stack = [AnyView(DictionaryPage())]
                    case "typing": stack = [AnyView(TypingPage())]
                    case "pill": stack = [AnyView(PillAndSoundsPage())]
                    case "speech": stack = [AnyView(SpeechAndMicrophonePage())]
                    case "privacy": stack = [AnyView(PrivacyAndDataPage())]
                    case "permissions": stack = [AnyView(PermissionsPage())]
                    case "licences": stack = [AnyView(LicensesPage())]
                    case "whatsnew": stack = [AnyView(WhatsNewPage())]
                    default: break
                    }
                }
            }
            if a.contains("-hidesidebar") { columns = .detailOnly }
            if a.contains("-menubarpanel") {
                menuPanel = FloatingPanel(size: NSSize(width: 320, height: 560), anchor: .topRight(inset: 8), clickThrough: false,
                                          content: AnyView(MenuBarContent(dictation: DictationController.shared).environment(settings).background(Color.nvBg)))
                menuPanel?.show()
            }
            if let i = a.firstIndex(of: "-pillphase"), i + 1 < a.count {
                let phases: [String: DictationController.Phase] = ["starting": .starting, "hold": .listening(locked: false), "locked": .listening(locked: true),
                                                                    "finishing": .finishing, "done": .done("Typed"), "copied": .done("Copied. Allow Accessibility to type it for you."), "failed": .failed("Allow the microphone in System Settings.")]
                if let p = phases[a[i + 1]] { DictationController.shared.debugShow(p) }
            }
            // `-dictate 20` starts a hands-free dictation and finishes it after 20 seconds, to test with `-wav`.
            if let i = a.firstIndex(of: "-dictate"), i + 1 < a.count, let secs = Double(a[i + 1]) {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    DictationController.shared.start(locked: true)
                    try? await Task.sleep(for: .seconds(secs))
                    DictationController.shared.stopFromMenu()
                }
            }
            if a.contains("-gatetest") { GateTest.start(settings: settings) }
            if a.contains("-draghelper") { PermissionDragHelper.shared.show(for: .inputMonitoring) }
        }
        #endif
        .animation(.smooth(duration: 0.2), value: page)
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenSettings)) { _ in
            if let p = SettingsPage.pending { page = Page(p); SettingsPage.pending = nil } else { page = .voiceTyping }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nvClosePages)) { _ in page = .voiceTyping }
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenDictation)) { _ in page = .voiceTyping }
        .background { shortcuts }
    }

    @ViewBuilder private var detail: some View {
        Group {
            if let top = stack.last {
                top.environment(\.macDepth, stack.count).id(stack.count)
            } else {
                root
            }
        }
        .environment(\.macPush, { view in stack.append(view) })
        .environment(\.macPop, { if !stack.isEmpty { stack.removeLast() } })
    }

    @ViewBuilder private var root: some View {
        switch page {
        case .voiceTyping: DictationSettingsPage().transition(.opacity)
        case .insights: InsightsPage().transition(.opacity)
        case .recent: RecentPage().transition(.opacity)
        default:
            if let settingsPage = page.settingsPage { SettingsView.destination(settingsPage).id(page).transition(.opacity) }
        }
    }


    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(Self.use, id: \.self) { p in
                    SidebarRow(title: p.title, symbol: p.symbol, selected: page == p, count: count(p)) { page = p }
                }
            }
            Text("Set up").font(.nv(size: 12, weight: .medium)).foregroundStyle(Color.nvMuted)
                .padding(.leading, 10).padding(.top, 18).padding(.bottom, 6).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 2) {
                ForEach(Self.setup, id: \.self) { p in
                    SidebarRow(title: p.title, symbol: p.symbol, selected: page == p, count: count(p)) { page = p }
                }
            }
            Spacer(minLength: 12)
            // What the one thing the app is for needs, always in view, with the way to About beside it.
            HStack(spacing: 0) {
                DictateHint()
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 10).frame(height: 38)
        }
        .padding(.horizontal, 12).padding(.top, Self.contentTop).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.nvSidebar.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
    }

    private func count(_ p: Page) -> Int? {
        switch p {
        case .recent: settings.dictation.keepHistory && !DictationController.shared.history.isEmpty ? DictationController.shared.history.count : nil
        default: nil
        }
    }

    /// Where the sidebar rows and the page start, from the top of the window.
    static let contentTop: CGFloat = 52

    /// Command-1 to Command-9 open the sidebar's rows in order.
    private var shortcuts: some View {
        ZStack {
            ForEach(Array(rows.enumerated()), id: \.element) { i, p in
                Button("") { page = p }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}


/// One row of a sidebar: an icon, a name and, when chosen, a soft light fill (the indigo stays in the icon).
struct SidebarRow: View {
    let title: String
    let symbol: String
    let selected: Bool
    var count: Int?
    var badge = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                NvIcon(name: symbol, size: 18).frame(width: 22)
                    .foregroundStyle(selected ? settings.accent : Color.nvInk.opacity(0.8))
                Text(title).font(.nv(size: 14, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if let count { Text("\(count)").font(.nv(size: 12)).foregroundStyle(Color.nvMuted) }
                if badge { Circle().fill(Color.nvDanger).frame(width: 7, height: 7) }
            }
            .foregroundStyle(Color.nvInk)
            .padding(.horizontal, 10).frame(height: Space.sidebarRow)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: Space.sidebarRadius))
            .contentShape(.rect(cornerRadius: Space.sidebarRadius))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var fill: Color {
        if selected { return settings.accentFill }
        return hover ? (scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05)) : .clear
    }
}


/// The sidebar button: a plain icon on the title bar, just after the close, minimise and zoom buttons, drawn like part of the window
/// (no glass, no border), and in the same place whether the sidebar is open or closed. Its icon shows which.
///
/// It sits in the title bar's own view as an AppKit button, because a SwiftUI button drawn there does not get the clicks. The window is
/// given an (empty) unified toolbar, which makes the title bar the taller modern kind, so the window buttons keep their usual margins.
private struct TitlebarSidebarButton: NSViewRepresentable {
    let open: Bool
    let toggle: () -> Void

    final class Coordinator: NSObject {
        var toggle: () -> Void = {}
        var button: NSButton?
        var shownOpen: Bool?
        @objc func press() { toggle() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let c = context.coordinator
        c.toggle = toggle
        let open = self.open
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "space.asit.nativity.main")
                toolbar.showsBaselineSeparator = false
                window.toolbar = toolbar
            }
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            if c.button == nil, let zoom = window.standardWindowButton(.zoomButton), let bar = zoom.superview {
                let button = NSButton(frame: .zero)
                button.isBordered = false
                button.bezelStyle = .regularSquare
                button.imagePosition = .imageOnly
                button.focusRingType = .none
                button.target = c
                button.action = #selector(Coordinator.press)
                button.translatesAutoresizingMaskIntoConstraints = false
                bar.addSubview(button)
                NSLayoutConstraint.activate([
                    button.leadingAnchor.constraint(equalTo: zoom.trailingAnchor, constant: 12),
                    button.centerYAnchor.constraint(equalTo: zoom.centerYAnchor),
                    button.widthAnchor.constraint(equalToConstant: 24),
                    button.heightAnchor.constraint(equalToConstant: 24),
                ])
                c.button = button
            }
            guard c.shownOpen != open, let button = c.button else { return }
            c.shownOpen = open
            let renderer = ImageRenderer(content: NvIcon(name: open ? "sidebar.open" : "sidebar.closed", size: 16).foregroundStyle(.black))
            renderer.scale = window.backingScaleFactor
            if let image = renderer.nsImage { image.isTemplate = true; button.image = image }
            // A quiet grey, like the window's own lettering: part of the window, not a control laid on it.
            button.contentTintColor = .tertiaryLabelColor
            button.toolTip = open ? "Hide the sidebar" : "Show the sidebar"
            button.setAccessibilityLabel(button.toolTip)
        }
    }
}
