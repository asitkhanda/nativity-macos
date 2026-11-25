import AppKit
import SwiftUI

/// The icon in the menu bar. It shows what Nativity is doing.
struct MenuBarIcon: View {
    let dictation: DictationController
    let meeting: MeetingController

    var body: some View {
        if meeting.isRecording {
            Image(systemName: "record.circle.fill")
        } else if case .listening = dictation.phase {
            Image(systemName: "waveform")
        } else {
            Image(systemName: "mic.fill")
        }
    }
}

/// What opens from the menu bar: dictate, take meeting notes, switch language, and the last things you dictated.
struct MenuBarContent: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow
    let dictation: DictationController
    let meeting: MeetingController
    private let perms = MacPermissions.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.vertical, 8)
            VStack(spacing: 6) {
                row(dictationTitle, symbol: "mic.fill", hint: settings.dictation.trigger.short) {
                    if dictation.phase == .idle { dictation.start() } else if case .listening = dictation.phase { dictation.stopFromMenu() }
                }
                if settings.experimental.showsMeetings || meeting.isRecording { row(meeting.isRecording ? "Stop meeting notes" : "Take meeting notes", symbol: meeting.isRecording ? "stop.circle.fill" : "person.2.wave.2.fill") {
                    if meeting.isRecording { Task { await meeting.stop() } } else { Task { await meeting.start() } }
                } }
            }
            Divider().padding(.vertical, 8)
            languageRow
            if !dictation.history.isEmpty {
                Divider().padding(.vertical, 8)
                Text("RECENT").font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Color.nvMuted).padding(.horizontal, 10)
                ForEach(dictation.history.prefix(3)) { record in
                    Button { Platform.copy(record.text) } label: {
                        Text(record.text).lineLimit(1).font(.system(size: 13)).foregroundStyle(Color.nvInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Copy")
                }
            }
            Divider().padding(.vertical, 8)
            row("Open Nativity", symbol: "macwindow") { openMain() }
            row("Settings…", symbol: "gearshape") { openMain(); NotificationCenter.default.post(name: .nvOpenSettings, object: nil) }
            row("Check for Updates…", symbol: "arrow.down.circle") { AppUpdater.shared.checkForUpdates() }
                .disabled(!AppUpdater.shared.canCheckForUpdates)
            row("Quit Nativity", symbol: "power") { NSApp.terminate(nil) }
        }
        .padding(12)
        .frame(width: 300)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nativity").font(.system(size: 15, weight: .heavy))
            Text(status).font(.system(size: 12)).foregroundStyle(statusIsProblem ? Color.nvDangerText : Color.nvMuted)
        }
        .padding(.horizontal, 10).padding(.top, 2)
    }

    private var status: String {
        if !settings.dictation.enabled { return "Dictation is off" }
        if !perms.dictationReady { return "Needs permission to type for you" }
        if !dictation.hotkeyActive { return "Starting up…" }
        let d = settings.dictation
        return d.mode == .hold ? "Hold \(d.trigger.name) to dictate" : "Press \(d.trigger.name) to dictate"
    }
    private var statusIsProblem: Bool { settings.dictation.enabled && !perms.dictationReady }

    private var dictationTitle: String {
        switch dictation.phase {
        case .idle: "Dictate now"
        case .listening: "Finish dictation"
        default: "Working…"
        }
    }

    private var languageRow: some View {
        @Bindable var settings = settings
        return HStack(spacing: 10) {
            Image(systemName: "globe").frame(width: 20)
            Text("Language")
            Spacer()
            Menu {
                ForEach(Languages.all) { l in Button(l.name) { settings.data.language = l.id } }
            } label: {
                HStack(spacing: 5) {
                    Text(settings.language.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(Color.nvInk).padding(.horizontal, 10).frame(height: 26)
                .background(Color.nvControl, in: .capsule)
                .overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
        }
        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvInk)
        .padding(.horizontal, 10).frame(height: 30)
    }

    private func row(_ title: String, symbol: String, hint: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20)
                Text(title)
                Spacer()
                if let hint { Text(hint).foregroundStyle(Color.nvMuted).font(.system(size: 12, weight: .medium)) }
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvInk)
            .padding(.horizontal, 10).frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(MenuRowStyle())
    }

    private func openMain() {
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.canBecomeMain }) { w.makeKeyAndOrderFront(nil) } else { openWindow(id: "main") }
    }
}

private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Color.nvTint : Color.clear, in: .rect(cornerRadius: 8))
    }
}
