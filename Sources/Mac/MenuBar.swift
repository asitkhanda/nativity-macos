import AppKit
import SwiftUI

/// The icon in the menu bar: a simplified B&W template version of the Nativity app icon, with a subtle live indicator when recording.
struct MenuBarIcon: View {
    let dictation: DictationController

    private var active: Bool {
        if case .listening = dictation.phase { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 3) {
            Image("MenuBarIcon")
                .renderingMode(.template)
            if active {
                Image(systemName: "circle.fill")
                    .font(.system(size: 6))
            }
        }
    }
}

/// What opens from the menu bar: dictate, switch language, and the last things you dictated.
struct MenuBarContent: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow
    let dictation: DictationController
    private let perms = MacPermissions.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.vertical, 8)
            VStack(spacing: 6) {
                row(dictationTitle, symbol: "mic.fill", hint: settings.dictation.triggerShort) {
                    if dictation.phase == .idle { dictation.start() } else if case .listening = dictation.phase { dictation.stopFromMenu() }
                }
            }
            Divider().padding(.vertical, 8)
            languageRow
            languageNotice
            if !dictation.history.isEmpty {
                Divider().padding(.vertical, 8)
                Text("RECENT").font(.nv(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(Color.nvMuted).padding(.horizontal, 10)
                ForEach(dictation.history.prefix(3)) { record in
                    Button { Platform.copy(record.text) } label: {
                        Text(record.text).lineLimit(1).font(.nv(size: 13)).foregroundStyle(Color.nvInk)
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
            row("Quit Nativity", symbol: "power") { AppDelegate.quitCompletely() }
        }
        .padding(12)
        .frame(width: 300)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nativity").font(.nv(size: 15, weight: .heavy))
            Text(status).font(.nv(size: 12)).foregroundStyle(statusIsProblem ? Color.nvDangerText : Color.nvMuted)
        }
        .padding(.horizontal, 10).padding(.top, 2)
    }

    private var status: String {
        if !settings.dictation.enabled { return "Dictation is off" }
        if !perms.dictationReady { return "Needs permission to type for you" }
        if !dictation.hotkeyActive { return "Starting up…" }
        let d = settings.dictation
        return d.mode == .hold ? "Hold \(d.triggerName) to dictate" : "Press \(d.triggerName) to dictate"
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
                ForEach(Languages.all) { l in Button(l.name) { LanguageSwitch.shared.change(to: l, settings: settings) } }
            } label: {
                HStack(spacing: 5) {
                    Text(settings.language.name).font(.nv(size: 12, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.nv(size: 8, weight: .semibold))
                }
                .foregroundStyle(Color.nvInk).padding(.horizontal, 10).frame(height: 26)
                .background(Color.nvControl, in: .capsule)
                .overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
        }
        .font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.nvInk)
        .padding(.horizontal, 10).frame(height: 30)
    }

    /// What happened when the language was switched: the model being downloaded, and a more precise one on offer.
    @ViewBuilder private var languageNotice: some View {
        if let notice = LanguageSwitch.shared.notice {
            VStack(alignment: .leading, spacing: 6) {
                Text(notice.title).font(.nv(size: 12, weight: .semibold)).foregroundStyle(Color.nvInk)
                Text(notice.message).font(.nv(size: 11.5)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let offer = notice.offer {
                        Button(offer.label) { LanguageSwitch.shared.accept(offer, settings: settings) }.buttonStyle(.glass(.primary))
                    }
                    Button(notice.offer == nil ? "OK" : "Not now") { LanguageSwitch.shared.dismiss() }.buttonStyle(.glass(.secondary))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.nvTint, in: .rect(cornerRadius: 10))
            .padding(.top, 4)
        }
    }

    private func row(_ title: String, symbol: String, hint: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20)
                Text(title)
                Spacer()
                if let hint { Text(hint).foregroundStyle(Color.nvMuted).font(.nv(size: 12, weight: .medium)) }
            }
            .font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.nvInk)
            .padding(.horizontal, 10).frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(MenuRowStyle())
    }

    private func openMain() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.canBecomeMain }) { w.makeKeyAndOrderFront(nil) } else { openWindow(id: "main") }
    }
}

private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Color.nvTint : Color.clear, in: .rect(cornerRadius: 8))
    }
}
