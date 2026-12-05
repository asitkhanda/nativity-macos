import SwiftUI

/// A key cap, drawn the way it looks on the keyboard, in the colours of the chosen theme.
struct KeyCap: View {
    let label: String
    var size: CGFloat = 84
    var pressed = false
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24)
                .fill(LinearGradient(colors: [settings.theme.accents[2].color(), settings.theme.base.color()], startPoint: .top, endPoint: .bottom))
                .shadow(color: settings.theme.base.color(0.45), radius: pressed ? 16 : 9, y: pressed ? 2 : 7)
            RoundedRectangle(cornerRadius: size * 0.24).strokeBorder(.white.opacity(0.35), lineWidth: 1)
            Text(label).font(.nv(size: size * 0.36, weight: .bold, design: .rounded)).foregroundStyle(settings.theme.ink)
                .lineLimit(1).minimumScaleFactor(0.4).padding(.horizontal, size * 0.08)
        }
        .frame(width: size, height: size * 0.9)
        .offset(y: pressed ? 4 : 0)
        .animation(.smooth(duration: 0.15), value: pressed)
    }
}

/// One permission: what it is for, and a button that goes to get it.
struct PermissionRow: View {
    let kind: MacPermissions.Kind
    var perms = MacPermissions.shared
    /// Set once Allow has been pressed: macOS only tells a running app about Accessibility and Input Monitoring when it next opens.
    @State private var asked = false

    private var symbol: String {
        switch kind {
        case .microphone: "mic"
        case .accessibility: "hand.raised"
        case .inputMonitoring: "keyboard"
        }
    }

    /// Opens a fresh copy of the app and quits this one, so a permission that was just switched on is read.
    private static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", Bundle.main.bundlePath]
        try? p.run()
        // The app stays in the menu bar when it is asked to quit, so end it outright once the new copy is on its way.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { exit(0) }
    }

    var body: some View {
        let ok = perms.granted(kind)
        NvRow(symbol: symbol, title: kind.title, detail: kind.reason) {
            if ok {
                Label("Allowed", systemImage: "checkmark").font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.green)
            } else if kind == .microphone && perms.microphoneDenied {
                Button("Open Settings") { perms.open(kind) }.buttonStyle(.glass(.primary))
            } else {
                HStack(spacing: 8) {
                    // After Allow, or when the switch is already on in System Settings, a restart is what makes macOS tell the app.
                    if asked && kind != .microphone {
                        Button("Restart Nativity") { Self.relaunch() }.buttonStyle(.glass(.primary))
                            .help("macOS tells an open app about this permission only when it starts. Turn Nativity on in System Settings, then restart.")
                    }
                    Button("Allow") { perms.request(kind); asked = true }.buttonStyle(.glass(asked && kind != .microphone ? .secondary : .primary))
                }
            }
        }
    }
}

/// Dictation: what to hold, whether it can work yet, a box to try it in, and what you have dictated.
struct DictationPage: View {
    @Environment(AppSettings.self) private var settings
    private let dictation = DictationController.shared
    private let perms = MacPermissions.shared
    @State private var sample = ""

    var body: some View {
        @Bindable var settings = settings
        let d = settings.dictation
        let holding: Bool = { if case .listening = dictation.phase { true } else { false } }()
        NvPage(title: "Dictation", subtitle: "Speak instead of typing, in any app.") {
            Toggle("", isOn: $settings.dictation.enabled).labelsHidden().toggleStyle(.switch)
        } content: {
            HStack(spacing: 22) {
                KeyCap(label: d.triggerShort, size: 64, pressed: holding)
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.mode == .hold ? "Hold \(d.triggerName), speak, let go" : "Press \(d.triggerName) to start and again to stop")
                        .font(.nv(size: 17, weight: .semibold))
                    Text("Tap it quickly to keep listening hands-free. Escape cancels.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                }
                Spacer(minLength: 0)
            }
            .padding(22).nvCard()

            // The fn key only dictates cleanly once macOS has let go of it, so this stays here until it has.
            if d.enabled { KeyConflictNotice(essentialOnly: true) }

            if d.enabled && !perms.dictationReady {
                NvSection(title: "Set up") {
                    ForEach(Array([MacPermissions.Kind.microphone, .accessibility, .inputMonitoring].enumerated()), id: \.element) { i, kind in
                        if i > 0 { NvDivider() }
                        PermissionRow(kind: kind)
                    }
                }
            }

            NvSection(title: "Try it") {
                NvTextArea(text: $sample, placeholder: "Click here, then hold \(d.triggerShort) and speak")
            }

            recent
        }
        .onAppear { perms.refresh() }
    }

    @ViewBuilder private var recent: some View {
        let items = Array(dictation.history.prefix(6))
        if !settings.dictation.keepHistory {
            EmptyView()
        } else if items.isEmpty {
            Text("What you dictate shows up here.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
        } else {
            NvSection(title: "Recent · \(dictation.wordsToday) words today") {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, record in
                    if i > 0 { NvDivider(inset: 18) }
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.text).font(.nv(size: 15)).lineLimit(2)
                            Text([record.date.formatted(.dateTime.hour().minute()), record.app].compactMap { $0 }.joined(separator: " · "))
                                .font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                        }
                        Spacer(minLength: 12)
                        Button { Platform.copy(record.text) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Copy")
                        Button { dictation.remove(record.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Remove")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11)
                }
            }
        }
    }
}


/// What you have dictated, newest first: a plain list under Today / Yesterday / Earlier, a line each.
struct RecentPage: View {
    @Environment(AppSettings.self) private var settings
    private let dictation = DictationController.shared
    @State private var filter: Filter = .all
    @State private var query = ""
    @State private var searching = false

    enum Filter: Hashable { case all, today, earlier }

    private func group(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        if let w = cal.dateInterval(of: .weekOfYear, for: .now), w.contains(d) { return "This week" }
        return "Earlier"
    }

    var body: some View {
        let all = Array(dictation.history.prefix(200))
        let items = all.filter { r in
            (filter == .all || (filter == .today) == Calendar.current.isDateInToday(r.date))
                && (query.isEmpty || r.text.localizedCaseInsensitiveContains(query))
        }
        let groups = ["Today", "Yesterday", "This week", "Earlier"].compactMap { name -> (String, [DictationRecord])? in
            let g = items.filter { group($0.date) == name }
            return g.isEmpty ? nil : (name, g)
        }
        NvPage(title: "Recent", subtitle: settings.dictation.keepHistory ? "\(dictation.wordsToday) words today" : nil) {
            Button { withAnimation(.smooth(duration: 0.2)) { searching.toggle(); if !searching { query = "" } } } label: {
                Image(systemName: "magnifyingglass").font(.nv(size: 14, weight: .medium)).frame(width: 28, height: 28).contentShape(.rect)
            }
            .buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Search")
        } content: {
            if !settings.dictation.keepHistory {
                Text("History is switched off. Turn it on in Voice typing to keep what you dictate here.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
            } else if all.isEmpty {
                Text("What you dictate shows up here.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
            } else {
                NvSegmented(selection: $filter, options: [.all, .today, .earlier],
                            label: { $0 == .all ? "All" : $0 == .today ? "Today" : "Earlier" },
                            count: { f in f == .all ? all.count : all.filter { (f == .today) == Calendar.current.isDateInToday($0.date) }.count })
                if searching { NvSearchBar(text: $query, prompt: "Search what you dictated", autofocus: true) }
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groups, id: \.0) { name, rows in
                        VStack(alignment: .leading, spacing: 2) {
                            NvSectionHeader(name).padding(.bottom, 4)
                            ForEach(rows) { record in RecentRow(record: record) }
                        }
                    }
                    if groups.isEmpty { Text("Nothing matches.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 12) }
                }
            }
        }
    }
}

private struct RecentRow: View {
    let record: DictationRecord
    private let dictation = DictationController.shared
    @State private var copied = false
    @State private var hover = false

    var body: some View {
        NvListRow {
            if let app = record.app { NvChip(label: app, color: .nvAccentText) }
            Text(record.text).font(.nv(size: 14)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            if hover || copied {
                Button { Platform.copy(record.text); copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false } } label: {
                    HStack(spacing: 5) {
                        Circle().fill(copied ? Color.green : Color.orange).frame(width: 6, height: 6)
                        Text(copied ? "Copied" : "Copy").font(.nv(size: 12, weight: .medium)).foregroundStyle(Color.nvInk.opacity(0.85))
                    }
                    .padding(.horizontal, 8).frame(height: Space.chip)
                    .background((copied ? Color.green : Color.orange).opacity(0.14), in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                Button { dictation.remove(record.id) } label: { Image(systemName: "xmark").font(.nv(size: 11)) }
                    .buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Remove")
            }
            Text(record.date.formatted(.dateTime.hour().minute())).font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .onHover { hover = $0 }
    }
}
