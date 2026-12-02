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
    @State private var showPrivacy = false

    var body: some View {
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
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value).foregroundStyle(Color.nvMuted).textSelection(.enabled)
        }
    }
}

private struct PrivacyPolicySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Privacy Policy").font(.nv(size: 22, weight: .bold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.nvSmall(.secondary))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Nativity processes your speech on this Mac whenever an offline model is active. Audio never leaves your device in offline mode.")
                    Text("When you choose an online speech service (Sarvam, Chariot, or ElevenLabs), audio is streamed directly from your Mac to that service using your own API key. Your API keys are stored locally on your device.")
                    Text("Nativity does not collect analytics, usage telemetry, or account profiles. All Insights metrics are computed locally from your saved history and transcripts.")
                }
                .font(.nv(size: 14))
                .foregroundStyle(Color.nvMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(24)
        .frame(width: 460, height: 320)
    }
}

#if os(macOS)
/// Settings, About: check for a newer version now, and whether to install new versions without asking.
private struct UpdatesSection: View {
    @Bindable private var updater = AppUpdater.shared

    var body: some View {
        Section {
Group {
            Toggle("Automatically download and install updates", isOn: $updater.automaticallyInstalls)
            LabeledContent("Updates") {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }.glassRows()
} footer: {
            Text("Nativity checks for a new version once a day. When this is off, it asks before downloading anything.")
        }
    }
}
#endif
