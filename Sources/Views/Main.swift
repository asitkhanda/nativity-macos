import SwiftUI

struct MainView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Transcriber.self) private var tr
    @State private var showClear = false
    @State private var showDenied = false
    @State private var path: [Route] = []
    @State private var follower = LevelFollower()

    enum Route: Hashable {
        case settings, experimental, saved, licenses
        #if DEBUG
        case licenseDetail(String), about, support
        #endif
        case detail(UUID)
    }
    /// The recording that was just saved, shown for a few seconds with a way to open it.
    @State private var savedToast: UUID?

    /// Changes whenever the model that would be used changes (service, language, tier, or it finishing downloading).
    private var warmKey: String {
        let ready = settings.offlinePackage.map { OfflineModelStore.shared.isInstalled($0) } ?? false
        return "\(settings.data.provider?.rawValue ?? "")|\(settings.data.language)|\(settings.offlineTier.rawValue)|\(ready)|\(scenePhaseActive)"
    }
    @Environment(\.scenePhase) private var scenePhase
    private var scenePhaseActive: Bool { scenePhase == .active }

    #if DEBUG
    // `-listen` holds the listening look with a made-up voice, for checking the visuals without a live connection.
    private let simulate = CommandLine.arguments.contains("-listen")
    @State private var simStarted = false
    private var listening: Bool { tr.isActive || (simulate && simStarted) }
    #else
    private let simulate = false
    private var listening: Bool { tr.isActive }
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
                // A wide window held sideways gets a side panel for the controls, on the side of the hand that holds the device.
                #if os(macOS)
                let split = true
                #else
                let split = geo.size.width >= 700 && geo.size.width > geo.size.height
                #endif
                Group {
                    if split { splitLayout(geo) } else { stackedLayout(geo) }
                }
                .overlay(alignment: .top) {
                    if let id = savedToast {
                        SavedToast { savedToast = nil; path.append(.detail(id)) }
                            .padding(.top, geo.safeAreaInsets.top + 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .settings: SettingsView()
                case .experimental: ExperimentalPage()
                case .saved: SavedList()
                case .licenses: LicensesPage()
                #if DEBUG
                case .about: AboutPage()
                case .support: SupportPage()
                case .licenseDetail(let name): LicenseDetail(entry: LicenseCatalog.groups.flatMap(\.entries).first { $0.name == name } ?? LicenseCatalog.groups[0].entries[0])
                #endif
                case .detail(let id): SavedDetail(id: id)
                }
            }
            .hideNavBar()
        }
        // With Offline chosen and its model installed, load the model while the screen is open, so listening starts at once.
        .task(id: warmKey) {
            guard settings.data.provider == .offline, let package = settings.offlinePackage, OfflineModelStore.shared.isInstalled(package) else { return }
            if package.tier == .lite {
                LiteEngine.shared.preload(package: package, directory: OfflineModelStore.shared.directory(package))
            } else {
                OfflineEngine.shared.preload(package: package, language: settings.data.language, directory: OfflineModelStore.shared.directory(package))
            }
        }
        .task {
            #if DEBUG
            // `-decode <wav>` reads a whole 16 kHz mono clip with the current offline model and logs the text, for checking a model.
            if let i = CommandLine.arguments.firstIndex(of: "-decode"), i + 1 < CommandLine.arguments.count, let package = settings.offlinePackage,
               let data = FileManager.default.contents(atPath: CommandLine.arguments[i + 1]), data.count > 44 {
                let pcm: [Float] = data.dropFirst(44).withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
                OfflineEngine.shared.load(package: package, language: settings.data.language, directory: OfflineModelStore.shared.directory(package)) { result in
                    switch result {
                    case .success(let d):
                        let t = Date()
                        let text = (try? d.transcribe(pcm, language: settings.data.language)) ?? "<failed>"
                        NSLog("DECODE %.2fs: %@", Date().timeIntervalSince(t), text)
                    case .failure(let e): NSLog("DECODE load failed: %@", "\(e)")
                    }
                }
            }
            // `-selftest` runs the experimental features on the saved transcripts and prints the results, for checking on a device.
            if CommandLine.arguments.contains("-selftest") {
                let packOK = FeaturePack.translation.isInstalled
                print("SELFTEST pack installed: \(packOK); Apple model: \(Summarizer.appleModelStatus)")
                for t in TranscriptStore.shared.all() {
                    let t0 = Date()
                    let en = try? await TranslationService.shared.translate(t.text, language: t.language)
                    print("SELFTEST [\(t.language)] translate \(Int(Date().timeIntervalSince(t0) * 1000)) ms mixed=\(TextLanguage.isMixed(t.text)):\n\(en?.english ?? "<failed>")")
                    let t1 = Date()
                    let sum = await Summarizer.summarize(t.text, language: t.language, english: en?.english)
                    print("SELFTEST [\(t.language)] summary(\(sum.method.rawValue)) \(Int(Date().timeIntervalSince(t1) * 1000)) ms:\n\(sum.text)\nnote: \(sum.note ?? "-")")
                    for target in ["hi", settings.experimental.myLanguage ?? "ta"] where target != t.language {
                        let t2 = Date()
                        let out = try? await TranslationService.shared.translate(t.text, from: t.language, to: target, englishIn: en?.english)
                        print("SELFTEST [\(t.language)->\(target)] \(Int(Date().timeIntervalSince(t2) * 1000)) ms:\n\(out?.text ?? "<failed>")")
                    }
                }
                print("SELFTEST done")
            }
            // `-removepack name` deletes a pack; `-getpack name` downloads it (and with `-cancelafter 8` cancels after that many seconds).
            if let i = CommandLine.arguments.firstIndex(of: "-removepack"), i + 1 < CommandLine.arguments.count, let pack = FeaturePack(rawValue: CommandLine.arguments[i + 1]) {
                PackStore.shared.remove(pack)
                print("PACK \(pack.rawValue) removed, installed=\(pack.isInstalled)")
            }
            if let i = CommandLine.arguments.firstIndex(of: "-getpack"), i + 1 < CommandLine.arguments.count,
               let pack = FeaturePack(rawValue: CommandLine.arguments[i + 1]) {
                PackStore.shared.get(pack)
                let cancelAfter = CommandLine.arguments.firstIndex(of: "-cancelafter").flatMap { Double(CommandLine.arguments[$0 + 1]) }
                var waited = 0.0
                while waited < 1200 {
                    try? await Task.sleep(for: .seconds(2)); waited += 2
                    let st = PackStore.shared.state(pack)
                    print("PACK \(pack.rawValue) \(st) installed=\(pack.isInstalled) version=\(pack.installedVersion) update=\(PackStore.shared.updateAvailable(pack))")
                    if let c = cancelAfter, waited >= c { PackStore.shared.cancel(pack); print("PACK cancelled"); break }
                    if case .downloading = st { continue }
                    break
                }
            }
            // `-snap` walks the screens and saves a picture of each into Documents.
            if CommandLine.arguments.contains("-snap") {
                func pause() async { try? await Task.sleep(for: .seconds(1.8)) }
                await pause(); DebugSnap.take("1-main")
                path = [.settings]; await pause(); DebugSnap.take("2-settings")
                path.append(.experimental); await pause(); DebugSnap.take("3-experimental")
                path.append(.saved); await pause(); DebugSnap.take("4-saved")
                let mode = CommandLine.arguments.firstIndex(of: "-snapmode").map { CommandLine.arguments[$0 + 1] } ?? "original"
                for (i, t) in TranscriptStore.shared.all().enumerated() {
                    path.append(.detail(t.id)); await pause(); await pause()
                    if mode != "original" { try? await Task.sleep(for: .seconds(14)) }   // a translation takes a few seconds on a phone
                    DebugSnap.take("5-detail\(i)-\(mode)"); path.removeLast()
                }
                print("SNAP done")
            }
            // `-licenses` opens the licences list, and `-licenses WeSpeaker` that entry, for checking them.
            if let i = CommandLine.arguments.firstIndex(of: "-licenses") {
                path = [.settings, .licenses]
                if i + 1 < CommandLine.arguments.count, !CommandLine.arguments[i + 1].hasPrefix("-") { path.append(.licenseDetail(CommandLine.arguments[i + 1])) }
            }
            // `-about` and `-support` open those pages straight away.
            if CommandLine.arguments.contains("-about") { path = [.settings, .about] }
            if CommandLine.arguments.contains("-support") { path = [.settings, .support] }
            // `-settings` opens Settings straight away, for checking it.
            if CommandLine.arguments.contains("-settings") { path.append(.settings) }
            // `-snapout dir -snapname n` takes one picture of the current screen after it has settled, and quits.
            if CommandLine.arguments.contains("-snapout") {
                if CommandLine.arguments.contains("-experimental") { path = [.settings, .experimental] }
                if CommandLine.arguments.contains("-savedlist") { path = [.settings, .experimental, .saved] }
                try? await Task.sleep(for: .seconds(4))
                DebugSnap.take(CommandLine.arguments.firstIndex(of: "-snapname").map { CommandLine.arguments[$0 + 1] } ?? "shot")
                try? await Task.sleep(for: .seconds(1))
                exit(0)
            }
            if simulate { try? await Task.sleep(for: .seconds(2)); simStarted = true }
            // `-dl` starts downloading the offline model for the current language and tier, for testing download speed.
            if CommandLine.arguments.contains("-dl"), let package = settings.offlinePackage { OfflineModelStore.shared.download(package) }
            // `-autostart` begins listening on launch, for testing with `-wav`.
            if CommandLine.arguments.contains("-autostart") { try? await Task.sleep(for: .seconds(1)); _ = await tr.start(settings) }
            #endif
        }
        // When a recording ends and was saved, say so, and offer to open it.
        .onChange(of: tr.lastSavedID) { _, id in
            guard let id else { return }
            withAnimation(.smooth) { savedToast = id }
            AccessibilityNotification.Announcement("Transcript saved").post()
            Task {
                try? await Task.sleep(for: .seconds(8))
                if savedToast == id { withAnimation(.smooth) { savedToast = nil } }
            }
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: .nvToggleListening)) { _ in toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .nvClearTranscript)) { _ in if tr.hasText { showClear = true } }
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenSettings)) { _ in if path.last != .settings { path = [.settings] } }
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenSaved)) { _ in path = [.settings, .experimental, .saved] }
        .onReceive(NotificationCenter.default.publisher(for: .nvOpenLicences)) { _ in path = [.settings, .licenses] }
        #endif
        .sheet(isPresented: $showClear) { ClearSheet() }
        .fullScreenOrSheet(isPresented: $showDenied) { MicDeniedView() }
    }

    /// Portrait, and phones: the glow and controls along the bottom, the transcript above.
    private func stackedLayout(_ geo: GeometryProxy) -> some View {
        ZStack(alignment: .bottom) {
            Color.nvBg.ignoresSafeArea()
            let glowH = stripHeight(geo)
            stage(bottomInset: geo.safeAreaInsets.bottom, glowH: glowH)
            transcriptColumn(status: false)
                // Ends above the glow and the status line, so neither the words nor the status ever sit on the colour.
                .padding(.bottom, glowH + 40)
                .readableWidth(760)
            // The status always sits in the same place, just above the mic.
            status
                .padding(.bottom, geo.safeAreaInsets.bottom + 20 + 84 + 18)
                .ignoresSafeArea(edges: .bottom)
            controls
        }
    }

    /// Landscape on a wide screen: the gradient, mic, settings and clear in a panel at one side, the transcript on the other.
    private func splitLayout(_ geo: GeometryProxy) -> some View {
        // The panel takes a fifth of the width.
        let panelW = geo.size.width * 0.2
        let rightHanded = settings.data.hand == .right
        return ZStack(alignment: .bottom) {
            Color.nvBg.ignoresSafeArea()
            #if os(macOS)
            if settings.visualizer == .thin {
                // Like the colourful glow, it sits on the edge the mic panel is on and rises toward the transcript, so with the
                // panel on the right it runs along the right edge and grows leftward. The phone's bottom-edge glow, turned a quarter.
                GeometryReader { g in
                    ThinGlow(level: simulate ? { MicOrb.fakeVoice(Date.timeIntervalSinceReferenceDate) } : { [tr] in tr.level }, active: listening, cornerRadius: 26)
                        .frame(width: g.size.height, height: g.size.width)
                        .rotationEffect(.degrees(rightHanded ? -90 : 90))
                        .frame(width: g.size.width, height: g.size.height)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            #endif
            HStack(spacing: 0) {
                if !rightHanded { panel(width: panelW, bottomInset: geo.safeAreaInsets.bottom, fadeLeading: false) }
                transcriptColumn(status: true)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                if rightHanded { panel(width: panelW, bottomInset: geo.safeAreaInsets.bottom, fadeLeading: true) }
            }
            // The row must fill the whole window, as the panel lays its buttons out from the bottom edge.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The status line, with the diagnostics readout under it when that is switched on.
    private var status: some View {
        VStack(spacing: 2) {
            StatusLine(listening: listening, lang: settings.language)
                .frame(height: 32)
            if Diagnostics.shared.enabled && !Diagnostics.shared.latest.isEmpty {
                Text(Diagnostics.shared.latest)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.nvMuted)
            }
        }
    }

    /// The transcript, with the status line under it when the layout does not place the status itself.
    private func transcriptColumn(status showStatus: Bool) -> some View {
        VStack(spacing: 0) {
            TranscriptArea(listening: listening, onReconnect: toggle, onSettings: { path.append(.settings) })
                .padding(.top, 16)
            if showStatus { status }
        }
        .padding(.horizontal, 20)
    }

    /// The side panel. The glow fills the whole column and rises from the mic at the bottom, where the thumb rests; Settings
    /// and Clear stack above it, with Clear farthest from the thumb.
    private func panel(width: CGFloat, bottomInset: CGFloat, fadeLeading: Bool) -> some View {
        GeometryReader { pg in
            let bottomPad = bottomInset + 28
            let full = pg.size.height + pg.safeAreaInsets.top + pg.safeAreaInsets.bottom
            ZStack(alignment: .bottom) {
                if settings.visualizer == .thin {
                    // On a Mac the thin glow runs along the window's whole bottom edge instead (see splitLayout).
                    #if !os(macOS)
                    thinGlow.ignoresSafeArea()
                    #endif
                } else {
                    StageGlow(p: listening ? 1 : 0, trace: tr.trace, theme: settings.theme, simulate: simulate, vertical: true, waveLeading: fadeLeading, glowH: full, oy: full - bottomPad - 42)
                        .animation(stageTiming, value: listening)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .ignoresSafeArea()
                }
                GlassEffectContainer(spacing: 24) {
                    VStack(spacing: 22) {
                        // While listening, Clear and Settings slide off toward the outer edge of the screen, leaving only the mic.
                        clearButton.away(listening, by: fadeLeading ? width : -width)
                        settingsButton.away(listening, by: fadeLeading ? width : -width)
                        orb
                    }
                }
                // The glow expects the mic's centre bottomPad + 42 above the screen edge. Both are laid out in the same full-screen
                // frame (the safe area is ignored for the whole panel), so the inset is added here explicitly.
                .padding(.bottom, bottomPad)
            }
            // Always the panel's full height, so the buttons stay anchored to the bottom whichever visualizer is chosen.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea()
        }
        .frame(width: width)
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 24) {
            HStack {
                // While listening, the two side buttons slide off their own sides, leaving only the mic.
                if settings.data.hand == .right {
                    clearButton.away(listening, by: -160); Spacer(); orb; Spacer(); settingsButton.away(listening, by: 160)
                } else {
                    settingsButton.away(listening, by: -160); Spacer(); orb; Spacer(); clearButton.away(listening, by: 160)
                }
            }
        }
        .padding(.horizontal, 24)
        .readableWidth(600)
        .padding(.bottom, 20)
    }

    private var settingsButton: some View {
        Button { path.append(.settings) } label: {
            KIcon(icon: .settings, size: 40).frame(width: 64, height: 64)
                .macSurface(.circle)
        }
        .buttonStyle(KubaiPressStyle())
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Settings")
    }

    private var clearButton: some View {
        Button { showClear = true } label: {
            KIcon(icon: .trash, size: 40).frame(width: 64, height: 64)
                .macSurface(.circle)
        }
        .buttonStyle(KubaiPressStyle())
        .glassEffect(.regular.interactive(), in: .circle)
        .disabled(!tr.hasText)
        .opacity(tr.hasText ? 1 : 0.45)
        .animation(.smooth, value: tr.hasText)
        .accessibilityLabel("Clear text")
    }

    private var orb: some View {
        MicOrb(p: listening ? 1 : 0, follower: follower, level: tr.level, simulate: simulate, ink: settings.visualizer == .thin ? .nvInk : settings.theme.ink,
                beam: settings.visualizer == .thin ? !listening : nil, action: toggle)
            .animation(stageTiming, value: listening)
            .sensoryFeedback(.impact(weight: .light), trigger: listening)
            .accessibilityLabel(listening ? "Stop listening" : "Start listening")
    }

    /// Forward plays at normal speed; reverse at 1.1x, as in the design.
    private var stageTiming: Animation { .linear(duration: listening ? Motion.timeline : Motion.timeline / 1.1) }

    /// The glow takes the bottom third or so of the screen: the controls on the steady base, with room above them for the streaks.
    private func stripHeight(_ geo: GeometryProxy) -> CGFloat {
        max(200, (geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom) * 0.3)
    }

    @ViewBuilder
    private func stage(bottomInset: CGFloat, glowH: CGFloat) -> some View {
        if settings.visualizer == .thin {
            thinGlow.ignoresSafeArea()
        } else {
            let bottomPad = bottomInset + 20
            StageGlow(p: listening ? 1 : 0, trace: tr.trace, theme: settings.theme, simulate: simulate, glowH: glowH, oy: glowH - bottomPad - 42)
                .animation(stageTiming, value: listening)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// The thin gradient visualizer: it follows the same smoothed voice level as the mic bars.
    private var thinGlow: some View {
        ThinGlow(level: simulate ? { MicOrb.fakeVoice(Date.timeIntervalSinceReferenceDate) } : { [tr] in tr.level }, active: listening)
    }

    private func toggle() {
        if tr.status == .idle {
            Task {
                let r = await tr.start(settings)
                if r == .noMic { showDenied = true }
            }
        } else {
            Task { await tr.stop() }
        }
    }
}

private struct StatusLine: View {
    let listening: Bool
    let lang: Lang
    var body: some View {
        HStack(spacing: 8) {
            if listening { Circle().fill(Color.nvAccentText).frame(width: 8, height: 8).transition(.scale.combined(with: .opacity)) }
            Text("\(listening ? "Listening" : "Ready") · \(Text(lang.native).fontWeight(.regular))")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.nvMuted)
                .contentTransition(.opacity)
        }
        .animation(.smooth(duration: 0.4), value: listening)
    }
}

private struct TranscriptArea: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Transcriber.self) private var tr
    let listening: Bool
    let onReconnect: () -> Void
    let onSettings: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if !tr.hasText && !showError {
                    VStack(spacing: 12) {
                        Text("Tap the mic to begin").font(.system(size: 26, weight: .semibold)).tracking(-0.2)
                        Text("Words appear here as they are spoken, and stay centred so your eyes don't have to move.")
                            .font(.system(size: 16)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24)
                    .transition(.opacity.combined(with: .offset(y: -14)))
                }
                if tr.hasText { TranscriptView(live: listening, height: geo.size.height) }
                if showError { errorCard }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.smooth(duration: 0.4), value: tr.hasText)
        }
    }

    private var showError: Bool { tr.error != nil && tr.status == .idle }

    /// A glass card with plain, high-contrast text. The only colour is the small warning mark: red text and red fills on a dark
    /// page were hard to read, and the card now matches the rest of the app's glass.
    private var errorCard: some View {
        let offline = settings.data.provider == .offline
        // Offline that is not on the phone yet cannot be fixed by trying again, so the way forward is Settings.
        let needsSettings = offline && !settings.isReady(.offline)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: offline ? "arrow.down.circle.fill" : "wifi.exclamationmark")
                    .font(.system(size: 22, weight: .semibold)).foregroundStyle(Color.nvDangerText)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 6) {
                    Text(offline ? "Offline isn't ready yet" : "We lost the connection")
                        .font(.system(size: 18, weight: .bold)).foregroundStyle(Color.nvInk)
                    Text(tr.hasText ? "\(tr.error ?? "") Your text is safe above." : (tr.error ?? ""))
                        .font(.system(size: 15)).foregroundStyle(Color.nvInk.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    if needsSettings {
                        NvButton(title: "Open Settings", action: onSettings)
                        NvButton(title: "Try again", kind: .tint, action: onReconnect)
                    } else {
                        NvButton(title: offline ? "Try again" : "Reconnect", action: onReconnect)
                        NvButton(title: "Settings", kind: .tint, action: onSettings)
                    }
                }
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

private extension View {
    /// Slides a control off to one side and fades it while `gone` is true, and brings it back when it is false.
    func away(_ gone: Bool, by distance: CGFloat) -> some View {
        self
            .offset(x: gone ? distance : 0)
            .opacity(gone ? 0 : 1)
            .allowsHitTesting(!gone)
            .accessibilityHidden(gone)
            .animation(gone ? .smooth(duration: 0.5) : .smooth(duration: 0.5).delay(0.15), value: gone)
    }
}
