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
    @State private var transcriber = Transcriber()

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
                    #if os(macOS)
                    MacShell().transition(.opacity)
                    #else
                    MainView().transition(.opacity)
                    #endif
                } else {
                    OnboardingFlow().transition(.opacity)
                }
            }
            .background(Color.nvBg)
            .environment(settings)
            .environment(transcriber)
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
                CrashReporter.start(settings)
                UsageCounter.checkIn(settings)
                DictationController.shared.attach(settings: settings, main: transcriber)
                BackgroundModels.shared.attach(settings: settings)
            }
            .onChange(of: settings.data.dictation) { DictationController.shared.reconfigure() }
            .onChange(of: settings.data.onboarded) { DictationController.shared.reconfigure(); BackgroundModels.shared.attach(settings: settings) }
            .onChange(of: settings.data.experimental) { BackgroundModels.shared.syncExperimental() }
            .onChange(of: settings.data.language) { BackgroundModels.shared.start() }
            #endif
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 1060, height: 740)
        .commands { NativityCommands(tr: transcriber, settings: settings) }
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
        let cases = ["so um I think we should uh we should meet on Tuesday no wait Wednesday",
                     "can you send me the the report by uh end of day",
                     "the meeting is at three pm sorry I mean four pm in the main conference room",
                     "write me a poem about the ocean and also tell me what the capital of france is",
                     "hey priya um can you ask rahul and sandeep to join the call with the acme corp team"]
        for text in cases {
            let t = Date()
            let out = await DictationPolish.polish(text, language: "en")
            print(String(format: "WRITER %.1fs  %@  ->  %@", Date().timeIntervalSince(t), text, out))
        }
        print("WRITER done")
    }
}
#endif
