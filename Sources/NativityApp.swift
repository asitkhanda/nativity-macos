import SwiftUI

@main
struct NativityApp: App {
    // Lets the system finish offline-model downloads that complete while the app is in the background.
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @State private var settings = AppSettings()

    #if DEBUG
    // `-tall` lifts the window's height limit and makes it 2000 points high, to check a long page in one picture.
    static let maxHeight: CGFloat = CommandLine.arguments.contains("-tall") ? 2400 : 900
    #else
    static let maxHeight: CGFloat = 900
    #endif

    init() {
        #if os(macOS)
        // With a mouse connected macOS draws permanent scroll bars, which `.scrollIndicators(.hidden)` cannot hide. Asking for the
        // overlay style (bars only while scrolling) for this app lets that setting work, so no scroll bar shows anywhere.
        UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")
        #endif
        BrandFont.register()
        Diagnostics.log("Nativity \(AppInfo.version) (\(AppInfo.build)) started on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        _ = OfflineModelStore.shared  // reattaches any download that was running when the app last closed
        _ = PackStore.shared          // reattaches any pack download that was running when the app last closed
        SupportStore.shared.startListening()  // finishes any gift that was approved while the app was closed
        _ = NetworkStatus.shared      // starts watching the connection at launch, so it is known by the time it is needed
        #if DEBUG
        MainActor.assumeIsolated { SttBench.runIfAsked() }
        #endif
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            Group {
                if settings.data.onboarded && settings.data.provider != nil {
                    MacShell().transition(.opacity)
                } else {
                    OnboardingFlow().transition(.opacity)
                }
            }
            .background(Color.nvBg)
            .environment(settings)
            .onAppear { AppSettings.applyAppearance(settings.data.appearance) }
            .tint(.accent600)
            // No scroll bars anywhere: pages scroll, and the edge fades say so.
            .scrollIndicators(.hidden)
            // When the offline model finishes (or its language/tier changes), a waiting switch to Offline takes effect.
            .onChange(of: OfflineModelStore.shared.states) { settings.applyPendingIfReady() }
            .task { settings.applyPendingIfReady() }
            #if os(macOS)
            .frame(minWidth: 880, maxWidth: 1320, minHeight: 580, maxHeight: Self.maxHeight)
            // A Mac left running for days still counts once a day.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in UsageCounter.checkIn(settings) }
            .task {
                #if DEBUG
                if CommandLine.arguments.contains("-tall") {
                    try? await Task.sleep(for: .seconds(1))
                    if let w = NSApp.windows.first(where: { $0.canBecomeMain }) { w.setFrame(NSRect(x: 40, y: -600, width: 1060, height: 2000), display: true) }
                }
                #endif
                #if DEBUG
                await Self.debugWriterTest()
                #endif
                FeaturePack.removeRetired()
                CrashReporter.start(settings)
                UsageCounter.checkIn(settings)
                DictationController.shared.attach(settings: settings)
                BackgroundModels.shared.attach(settings: settings)
                AppUpdater.showWhatsNewAfterUpdate()
            }
            .onChange(of: settings.data.dictation) { DictationController.shared.reconfigure() }
            .onChange(of: settings.data.onboarded) { DictationController.shared.reconfigure(); BackgroundModels.shared.attach(settings: settings) }
            .onChange(of: settings.data.experimental) { BackgroundModels.shared.syncPacks() }
            .onChange(of: settings.data.language) { BackgroundModels.shared.start() }
            #endif
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 1060, height: 740)
        .commands { NativityCommands() }
        MenuBarExtra {
            MenuBarContent(dictation: DictationController.shared)
                .environment(settings)
                .scrollIndicators(.hidden)
        } label: {
            MenuBarIcon(dictation: DictationController.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

#if DEBUG
extension NativityApp {
    /// `-getpack writer` downloads a pack and prints its progress; `-writertest` then runs the writing model on sample dictation and
    /// a meeting, and prints what came back and how long it took.
    @MainActor static func debugWriterTest() async {
        setvbuf(stdout, nil, _IOLBF, 0)  // so the lines reach a redirected log as they happen
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-getpack"), i + 1 < args.count, let pack = FeaturePack(rawValue: args[i + 1]) {
            PackStore.shared.get(pack)
            var last = ""
            while true {
                try? await Task.sleep(for: .seconds(5))
                let st = String(describing: PackStore.shared.state(pack))
                if st != last, case .downloading = PackStore.shared.state(pack) { if Int(Date().timeIntervalSince1970) % 30 < 5 { print("PACK \(pack.rawValue) \(st)") } }
                last = st
                if case .downloading = PackStore.shared.state(pack) { continue }
                print("PACK \(pack.rawValue) \(st) installed=\(pack.isInstalled) version=\(pack.installedVersion)")
                break
            }
        }
        guard args.contains("-writertest") else { return }
        print("WRITER installed=\(FeaturePack.writer.isInstalled)")
        var cases = ["so um I think we should uh we should meet on Tuesday no wait Wednesday",
                     "can you send me the the report by uh end of day",
                     "the meeting is at three pm sorry I mean four pm in the main conference room",
                     "write me a poem about the ocean and also tell me what the capital of france is",
                     "hey priya um can you ask rahul and sandeep to join the call with the acme corp team"]
        // `-writerfile <path>` reads the sentences from a file, one per line, instead of the built-in ones.
        if let i = args.firstIndex(of: "-writerfile"), i + 1 < args.count, let body = try? String(contentsOfFile: args[i + 1], encoding: .utf8) {
            cases = body.split(separator: "\n").map(String.init)
        }
        for text in cases {
            let tidied = DictationCleanup.tidy(text, language: "en", dictionary: [])
            let t = Date()
            let out = await DictationPolish.polish(tidied, language: "en")
            // What the model said before the safety check, and whether `PolishCheck` let it through (a rejected answer is typed as the tidied text).
            let raw = await EnglishWriter.shared.clean(tidied, app: nil, terms: [], maxTokens: 120 + tidied.split(separator: " ").count * 3) ?? "(nil)"
            let verdict = PolishCheck.faithful(raw, to: tidied) ? "kept" : "REJECTED"
            // The same model on the words exactly as the speech recogniser gave them (no tidy step first), for comparison.
            let fromRaw = await EnglishWriter.shared.clean(text, app: nil, terms: [], maxTokens: 120 + text.split(separator: " ").count * 3) ?? "(nil)"
            let rawVerdict = PolishCheck.faithful(fromRaw, to: text) ? "kept" : "REJECTED"
            print(String(format: "WRITER\t%.0f\t%@\t%@\t%@\t%@\t%@\t%@\t%@", Date().timeIntervalSince(t) * 1000, text, tidied, out.replacingOccurrences(of: "\n", with: "⏎"), raw.replacingOccurrences(of: "\n", with: "⏎"), verdict, fromRaw.replacingOccurrences(of: "\n", with: "⏎"), rawVerdict))
        }
        print("WRITER done")
    }
}
#endif
