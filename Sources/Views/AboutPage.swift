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
    var body: some View {
        PlatformList {
            Section {
Group {
                row("App", AppInfo.name)
                row("Version", AppInfo.version)
                row("Build", AppInfo.build)
            }.glassRows()
}
            Section {
Group {
                LabeledContent("Created by") {
                    Link(AppInfo.creator, destination: AppInfo.website)
                }
                LabeledContent("Support") {
                    Link(AppInfo.email, destination: URL(string: "mailto:\(AppInfo.email)")!)
                }
            }.glassRows()
} footer: {
                Text("Questions, problems or ideas are welcome by email.")
            }
        }
        .settingsListStyle()
        .navigationTitle("About")
        .inlineNavTitle()
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value).foregroundStyle(Color.nvMuted).textSelection(.enabled)
        }
    }
}
