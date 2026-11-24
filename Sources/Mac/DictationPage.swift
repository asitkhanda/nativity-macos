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
            Text(label).font(.system(size: size * 0.36, weight: .bold, design: .rounded)).foregroundStyle(settings.theme.ink)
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

    private var symbol: String {
        switch kind {
        case .microphone: "mic"
        case .accessibility: "hand.raised"
        case .inputMonitoring: "keyboard"
        case .systemAudio: "speaker.wave.2"
        case .calendar: "calendar"
        }
    }

    var body: some View {
        let ok = perms.granted(kind)
        NvRow(symbol: symbol, title: kind.title, detail: kind.reason) {
            if ok {
                Label("Allowed", systemImage: "checkmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.green)
            } else {
                Button("Allow") { perms.request(kind) }.buttonStyle(.glass(.primary))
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
                KeyCap(label: d.trigger.short, size: 64, pressed: holding)
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.mode == .hold ? "Hold \(d.trigger.name), speak, let go" : "Press \(d.trigger.name) to start and again to stop")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Tap it quickly to keep listening hands-free. Escape cancels.").font(.system(size: 13)).foregroundStyle(Color.nvMuted)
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
                NvTextArea(text: $sample, placeholder: "Click here, then hold \(d.trigger.short) and speak")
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
            Text("What you dictate shows up here.").font(.system(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
        } else {
            NvSection(title: "Recent · \(dictation.wordsToday) words today") {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, record in
                    if i > 0 { NvDivider(inset: 18) }
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.text).font(.system(size: 15)).lineLimit(2)
                            Text([record.date.formatted(.dateTime.hour().minute()), record.app].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 12)).foregroundStyle(Color.nvMuted)
                        }
                        Spacer(minLength: 12)
                        Button { Platform.copy(record.text) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Copy")
                        Button { dictation.remove(record.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Remove")
                    }
                    .padding(.horizontal, 18).padding(.vertical, 14)
                }
            }
        }
    }
}


/// What you have dictated, newest first.
struct RecentPage: View {
    @Environment(AppSettings.self) private var settings
    private let dictation = DictationController.shared

    var body: some View {
        NvPage(title: "Recent", subtitle: settings.dictation.keepHistory ? "\(dictation.wordsToday) words today" : nil) {
            let items = Array(dictation.history.prefix(100))
            if !settings.dictation.keepHistory {
                Text("History is switched off. Turn it on in Voice typing to keep what you dictate here.").font(.system(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
            } else if items.isEmpty {
                Text("What you dictate shows up here.").font(.system(size: 13)).foregroundStyle(Color.nvMuted).padding(.leading, 6)
            } else {
                NvSection {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, record in
                        if i > 0 { NvDivider(inset: 18) }
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(record.text).font(.system(size: 15)).lineLimit(3)
                                Text([record.date.formatted(.dateTime.hour().minute()), record.app].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 12)).foregroundStyle(Color.nvMuted)
                            }
                            Spacer(minLength: 12)
                            Button { Platform.copy(record.text) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Copy")
                            Button { dictation.remove(record.id) } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted).help("Remove")
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                    }
                }
            }
        }
    }
}
