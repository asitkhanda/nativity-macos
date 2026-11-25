import SwiftUI

/// The Mac's window: one glass sidebar and the page beside it. Voice typing holds every dictation setting; Experimental holds the
/// features still being tested (and their settings); there is no separate Settings area to go into and come back out of.
struct MacShell: View {
    enum Page: Hashable {
        case voiceTyping, model, language, appearance, experimental, about, licences, recent, transcribe, meetings

        var title: String {
            switch self {
            case .voiceTyping: "Voice typing"
            case .model: "Model"
            case .language: "Language"
            case .appearance: "Appearance"
            case .experimental: "Experimental"
            case .about: "About"
            case .licences: "Licences"
            case .recent: "Recent"
            case .transcribe: "Transcribe"
            case .meetings: "Meetings"
            }
        }

        var symbol: String {
            switch self {
            case .voiceTyping: "mic"
            case .model: "ai.model"
            case .language: "globe"
            case .appearance: "circle.lefthalf.filled"
            case .experimental: "flask"
            case .about: "info.circle"
            case .licences: "doc.text"
            case .recent: "clock"
            case .transcribe: "text.alignleft"
            case .meetings: "person.2.wave.2"
            }
        }

        /// The page a Settings page of the shared code maps to.
        init(_ settings: SettingsPage) {
            switch settings {
            case .service: self = .model
            case .language: self = .language
            case .appearance, .theme, .visualizer, .textSize, .layout: self = .appearance
            case .experimental, .meetings: self = .experimental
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
    @State private var openMeeting: UUID?
    @State private var columns: NavigationSplitViewVisibility = .all
    /// Pages opened from the current page, newest last. Choosing anything in the sidebar starts afresh.
    @State private var stack: [AnyView] = []
    private let meeting = MeetingController.shared
    #if DEBUG
    @State private var menuPanel: FloatingPanel<AnyView>?
    #endif

    /// The rows of the sidebar, in order. Transcribe and Meetings appear only once they are switched on under Experimental.
    private var rows: [Page] {
        var list: [Page] = [.voiceTyping, .model, .language, .appearance, .experimental]
        if settings.experimental.showsTranscribe { list.append(.transcribe) }
        if settings.experimental.showsMeetings { list.append(.meetings) }
        return list + [.about, .licences]
    }

    /// The sidebar does not resize: wide enough for every name on one line ("Experimental", "Meetings", "Transcribe"), with room
    /// for a larger text size.
    static let sidebarWidth: CGFloat = 232

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar.navigationSplitViewColumnWidth(Self.sidebarWidth).toolbar(removing: .sidebarToggle)
        } detail: {
            ZStack { detail.padding(.top, Self.contentTop - 14) }
                .ignoresSafeArea(.container, edges: .top)
                .background(NvBackdrop())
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
        .onChange(of: rows) { _, rows in if !rows.contains(page), page != .recent { page = .voiceTyping } }
        #if DEBUG
        .onAppear {
            // `-settings` and `-page dictation` open a page straight away, for checking it.
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "-page"), i + 1 < a.count {
                let all: [String: SettingsPage] = ["dictation": .dictation, "meetings": .meetings, "service": .service, "language": .language, "appearance": .appearance, "theme": .theme, "visualizer": .visualizer, "textsize": .textSize, "experimental": .experimental, "about": .about, "licences": .licences]
                if let p = all[a[i + 1]] { page = Page(p) }
                if a[i + 1] == "recent" { page = .recent }
            }
            if a.contains("-openmeeting") { page = .meetings; openMeeting = TranscriptStore.shared.all().first(where: \.isMeeting)?.id }
            if a.contains("-menubarpanel") {
                menuPanel = FloatingPanel(size: NSSize(width: 320, height: 560), anchor: .topRight(inset: 8), clickThrough: false,
                                          content: AnyView(MenuBarContent(dictation: DictationController.shared, meeting: MeetingController.shared).environment(settings).background(Color.nvBg).preferredColorScheme(settings.colorScheme)))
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
            if a.contains("-livepill") { MeetingController.shared.debugLive() }
            if a.contains("-pills") {
                DictationController.shared.debugShow(.listening(locked: true))
                MeetingDetector.shared.debugOffer()
            }
            if let i = a.firstIndex(of: "-tab"), i + 1 < a.count {
                switch a[i + 1] { case "transcribe": page = .transcribe; case "meetings": page = .meetings; default: page = .voiceTyping }
            }
        }
        #endif
        .animation(.smooth(duration: 0.2), value: page)
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenSettings)) { _ in
            if let p = SettingsPage.pending { page = Page(p); SettingsPage.pending = nil } else { page = .voiceTyping }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nvClosePages)) { _ in page = .voiceTyping }
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenMeetings)) { note in
            page = settings.experimental.showsMeetings ? .meetings : .experimental
            if let id = note.object as? UUID { openMeeting = id }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenDictation)) { _ in page = .voiceTyping }
        .onReceive(NotificationCenter.default.publisher(for: .nvToggleListening)) { _ in page = settings.experimental.showsTranscribe ? .transcribe : .voiceTyping }
        .onReceive(NotificationCenter.default.publisher(for: .nvStartMeeting)) { _ in
            page = settings.experimental.showsMeetings ? .meetings : .experimental
            if settings.experimental.showsMeetings { Task { await meeting.start() } }
        }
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
        case .recent: RecentPage().transition(.opacity)
        case .transcribe: MainView().transition(.opacity)
        case .meetings: MeetingsPage(openMeeting: $openMeeting).transition(.opacity)
        default:
            if let settingsPage = page.settingsPage { SettingsView.destination(settingsPage).id(page).transition(.opacity) }
        }
    }


    // MARK: Sidebar

    private var sidebar: some View {
        // Plain rows, not a List: every row, Recent included, gets exactly the same side margins, and the highlight runs the full
        // width of that column.
        VStack(spacing: 3) {
            ForEach(rows, id: \.self) { p in
                SidebarRow(title: p.title, symbol: p.symbol, selected: page == p, badge: p == .meetings ? meeting.isRecording : false) { page = p }
            }
            Spacer(minLength: 12)
            // What you have dictated, kept where it is always one click away.
            SidebarRow(title: Page.recent.title, symbol: Page.recent.symbol, selected: page == .recent) { page = .recent }
        }
        .padding(.horizontal, 10).padding(.top, Self.contentTop).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The title bar is the tall kind (it places the window buttons like other Mac apps), but it is see-through: the rows start
        // just below the window buttons, not below the full bar.
        .ignoresSafeArea(.container, edges: .top)
    }

    /// Where the sidebar rows and the page start, from the top of the window.
    static let contentTop: CGFloat = 56

    /// Command-1 opens Voice typing.
    private var shortcuts: some View {
        Button("") { page = .voiceTyping }.keyboardShortcut("1", modifiers: .command)
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}


/// One row of a sidebar: an icon, a name, and Nativity's indigo behind it when chosen.
struct SidebarRow: View {
    let title: String
    let symbol: String
    let selected: Bool
    var badge = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                NvIcon(name: symbol, size: 18).frame(width: 22)
                Text(title).font(.system(size: 14, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if badge { Circle().fill(Color.nvDanger).frame(width: 7, height: 7) }
            }
            .foregroundStyle(selected ? Color.white : Color.nvInk)
            .padding(.horizontal, 10).frame(height: 34)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accent600 : Color.clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
        .accessibilityAddTraits(selected ? .isSelected : [])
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
