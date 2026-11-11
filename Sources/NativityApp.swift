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

    init() {
        _ = OfflineModelStore.shared  // reattaches any download that was running when the app last closed
        _ = PackStore.shared          // reattaches any pack download that was running when the app last closed
        SupportStore.shared.startListening()  // finishes any gift that was approved while the app was closed
        _ = NetworkStatus.shared      // starts watching the connection at launch, so it is known by the time it is needed
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if settings.data.onboarded && settings.data.provider != nil {
                    MainView().transition(.opacity)
                } else {
                    OnboardingFlow().transition(.opacity)
                }
            }
            .background(Color.nvBg)
            .environment(settings)
            .environment(transcriber)
            .preferredColorScheme(settings.colorScheme)
            .tint(.accent600)
            // When the offline model finishes (or its language/tier changes), a waiting switch to Offline takes effect.
            .onChange(of: OfflineModelStore.shared.states) { settings.applyPendingIfReady() }
            .task { settings.applyPendingIfReady() }
            #if os(macOS)
            .frame(minWidth: 760, maxWidth: 1180, minHeight: 540, maxHeight: 820)
            #endif
        }
        #if os(macOS)
        .windowResizability(.contentSize)
        .defaultSize(width: 980, height: 680)
        .commands { NativityCommands(tr: transcriber, settings: settings) }
        #endif
    }
}
