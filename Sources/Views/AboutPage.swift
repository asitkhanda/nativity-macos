import SwiftUI

/// The app's own name, version and build, read from the bundle so they are never out of date.
enum AppInfo {
    static var name: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Nativity" }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
    static let creator = "Asit Khanda"
    static let website = URL(string: "https://asit.work")!
    static let email = "dev@refrakted.com"
}

/// Settings, About: what the app is called, which version this is, who made it, and how to reach them.
struct AboutPage: View {
    @Environment(AppSettings.self) private var settings
    @State private var showPrivacy = false
    @State private var versionTaps = 0
    @State private var note: String?
    private let diagnostics = Diagnostics.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        #if os(macOS)
        NvPage(title: "About") {
            if let note { NvChip(label: note) }
        } content: {
            NvSection {
                NvRow(title: "App") { value(AppInfo.name) }
                NvDivider(inset: 16)
                // Tap the version number five times: debug mode, on or off. There is nothing to see until you do.
                NvRow(title: "Version") { value(AppInfo.version) }
                    .contentShape(.rect)
                    .onTapGesture {
                        versionTaps += 1
                        if versionTaps >= 5 {
                            versionTaps = 0
                            diagnostics.enabled.toggle()
                            flash(diagnostics.enabled ? "Debug mode on" : "Debug mode off")
                        }
                    }
                NvDivider(inset: 16)
                // Double tap the build number: there is nothing to see until you do.
                NvRow(title: "Build") { value(AppInfo.build) }
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { openURL(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!) }
            }
            if diagnostics.enabled { debugSection }
            UpdatesSection()
            NvSection(footer: "Once a day Nativity counts that it is being used, and if it ever crashes it counts that the next time it opens, so we can see how many people use it and fix what breaks. No name, no email, no crash report text, and nothing you say or type: only the app and macOS version. Turn it off any time.") {
                NvToggleRow(title: "Share anonymous usage counts", isOn: Binding(get: { settings.sharesUsage }, set: { settings.data.shareUsage = $0 }))
            }
            NvSection(footer: "Questions, problems or ideas are welcome by email.") {
                NvRow(title: "Created by") { Link(AppInfo.creator, destination: AppInfo.website).font(.nv(size: 13)) }
                NvDivider(inset: 16)
                NvRow(title: "Support") { Link(AppInfo.email, destination: URL(string: "mailto:\(AppInfo.email)")!).font(.nv(size: 13)) }
                NvDivider(inset: 16)
                PushLink { WhatsNewPage() } label: { NvLinkRow(title: "What's new", value: "Version \(AppInfo.version)") }
                NvDivider(inset: 16)
                Button { showPrivacy = true } label: { NvLinkRow(title: "Privacy Policy", value: "On-device first") }.buttonStyle(.plain)
                NvDivider(inset: 16)
                PushLink { LicensesPage() } label: { NvLinkRow(title: "Open-source licences", value: "View") }
                NvDivider(inset: 16)
                PushLink { SupportPage() } label: { NvLinkRow(title: "Support Nativity", value: "Optional gift") }
            }
        }
        .sheet(isPresented: $showPrivacy) { PrivacyPolicySheet() }
        #if DEBUG
        .onAppear { if CommandLine.arguments.contains("-privacysheet") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showPrivacy = true } } }
        #endif
        #else
        PlatformList {
            Section {
Group {
                row("App", AppInfo.name)
                row("Version", AppInfo.version)
                row("Build", AppInfo.build)
            }.glassRows()
}
            #if os(macOS)
            UpdatesSection()
            #endif
            Section {
Group {
                LabeledContent("Created by") {
                    Link(AppInfo.creator, destination: AppInfo.website)
                }
                LabeledContent("Support") {
                    Link(AppInfo.email, destination: URL(string: "mailto:\(AppInfo.email)")!)
                }
                Button { showPrivacy = true } label: {
                    LabeledContent("Privacy Policy") {
                        Text("On-device first").foregroundStyle(Color.nvMuted)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                PushLink { LicensesPage() } label: {
                    LabeledContent("Open-source licences") {
                        Text("View").foregroundStyle(Color.nvMuted)
                    }
                }
                PushLink { SupportPage() } label: {
                    LabeledContent("Support Nativity") {
                        Text("Optional gift").foregroundStyle(Color.nvMuted)
                    }
                }
            }.glassRows()
} footer: {
                Text("Questions, problems or ideas are welcome by email.")
            }
        }
        .settingsListStyle()
        .macPage("About")
        .sheet(isPresented: $showPrivacy) {
            PrivacyPolicySheet()
        }
        #endif
    }

    #if os(macOS)
    /// A line that shows for a moment beside the page title.
    private func flash(_ text: String) {
        withAnimation(.smooth) { note = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation(.smooth) { note = nil } }
    }

    /// Only while debug mode is on: where the log is kept, and ways to get it out.
    private var debugSection: some View {
        NvSection(title: "Debug mode", footer: "Timing and events are written to this file on this Mac. Nothing is sent anywhere. Tap the version number five times to switch this off.") {
            NvRow(symbol: "doc.text", title: "Log file", detail: Diagnostics.displayPath)
            NvDivider(inset: 16)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Clear") { diagnostics.clear(); flash("Log cleared") }.buttonStyle(.glass(.secondary))
                Button("Copy log") { Platform.copy(diagnostics.report); flash("Copied") }.buttonStyle(.glass(.secondary))
                Button("Show in Finder") { Platform.reveal(Diagnostics.fileURL) }.buttonStyle(.glass(.primary))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).font(.nv(size: 13)).foregroundStyle(Color.nvMuted).textSelection(.enabled)
    }
    #endif

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value).foregroundStyle(Color.nvMuted).textSelection(.enabled)
        }
    }
}

private struct PrivacyPolicySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NvSheet(title: "Privacy Policy", width: 460) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nativity processes your speech on this Mac whenever an offline model is active. Audio never leaves your device in offline mode.")
                Text("When you choose an online speech service (Sarvam, Chariot, or ElevenLabs), audio is streamed directly from your Mac to that service using your own API key. Your API keys are stored locally on your device.")
                Text("Nativity has no accounts and never sends what you say, type or save. Once a day it sends one anonymous count through TelemetryDeck, a privacy-first service, so we can see how many people use Nativity and which versions and Macs to support. If Nativity crashes, the next time it opens it sends one more count with only the crash's signal number, so we can fix what breaks: the app version, the macOS version, the Mac model, and a code made on this Mac that cannot be traced to you. You can turn this off in About. Insights are computed on this Mac from your own history.")
            }
        } actions: {
            Button("Done") { dismiss() }.buttonStyle(.glass(.primary)).keyboardShortcut(.defaultAction)
        }
    }
}

#if os(macOS)
/// Settings, About: check for a newer version now, and whether to install new versions without asking.
private struct UpdatesSection: View {
    @Bindable private var updater = AppUpdater.shared

    var body: some View {
        NvSection(footer: "Nativity checks for a new version once a day. When this is off, it asks before downloading anything.") {
            NvToggleRow(title: "Automatically download and install updates", isOn: $updater.automaticallyInstalls)
            NvDivider(inset: 16)
            NvRow(title: "Updates") {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .buttonStyle(.glass(.secondary))
                    .disabled(!updater.canCheckForUpdates)
            }
        }
    }
}
#endif
