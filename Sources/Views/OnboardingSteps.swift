import AVFoundation
import SwiftUI

// MARK: Entrance motion

/// Fades, rises and unblurs a piece of a screen into place. Staggering `delay` across the pieces of a step gives the
/// title-then-content rhythm. With Reduce Motion on, things simply appear.
private struct Entrance: ViewModifier {
    let delay: Double
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .opacity(on || reduce ? 1 : 0)
            .offset(y: on || reduce ? 0 : 16)
            .blur(radius: on || reduce ? 0 : 6)
            .onAppear { withAnimation(.smooth(duration: 0.65).delay(delay)) { on = true } }
    }
}

extension View {
    func entrance(_ delay: Double = 0) -> some View { modifier(Entrance(delay: delay)) }
}

private let successGreen = Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255)

// MARK: Language and download

/// Choose your mother tongue, then watch it download: one screen, so the state map you picked stays put and simply carries
/// on. Choosing swaps the carousel for the same map, grown to the middle of the screen, which then fills as the model arrives.
struct LanguageStep: View {
    private enum Phase { case choose, prepare }

    @Environment(AppSettings.self) private var settings
    let next: () -> Void
    @Namespace private var mapSpace
    @State private var phase: Phase = .choose
    @State private var query = ""
    @State private var current: String?
    @State private var tilt = Tilt()
    /// The cards other than the chosen one fade away just before the swap, so only the chosen map is left to carry on.
    @State private var fadingOthers = false
    /// The carousel is mounted hidden first and revealed once it has scrolled to the chosen language; until then the chosen card
    /// stands in for it, in exactly the same place. Otherwise it would visibly scroll in from the first language.
    @State private var carouselVisible = false
    @State private var advanced = false
    private let store = OfflineModelStore.shared

    var body: some View {
        let langs = Languages.all.filter(matches)
        let selected = Languages.byId(current ?? settings.data.language)
        let package = settings.offlinePackage
        let state = package.map { store.state($0) } ?? .notInstalled
        let ready = state == .installed
        StepFrame(step: phase == .choose ? 1 : 2, showProgress: true) {
            ZStack {
                if phase == .choose {
                    chooseBody(langs, selected: selected)
                } else {
                    prepareBody(selected, package: package, state: state, ready: ready)
                }
            }
        } footer: {
            if phase == .choose {
                NvButton(title: "Continue") { choose(selected) }
                    .transition(.opacity)
            } else if failed(state) {
                NvButton(title: "Try again") { retry(package) }
            } else {
                NvButton(title: ready ? "Continue" : "Getting ready…") { advance() }.disabled(!ready)
            }
        }
        .navigationBarBackButtonHidden(phase == .prepare)
        .toolbar {
            // Once the model is on its way, back returns to the carousel instead of leaving the screen.
            ToolbarItem(placement: .leadingBar) {
                if phase == .prepare {
                    Button { backToChoose() } label: { Image(systemName: "chevron.left").foregroundStyle(Color.nvInk) }
                        .accessibilityLabel("Back")
                }
            }
        }
        .onAppear {
            if current == nil { current = settings.data.language }
            tilt.start()
            if phase == .choose && !carouselVisible { revealCarousel(after: 0.35) }
        }
        .onDisappear { tilt.stop() }
        .onChange(of: current) { _, id in if let id, phase == .choose { settings.data.language = id } }
        .onChange(of: query) { _, _ in
            if let first = Languages.all.first(where: matches) { current = first.id }
        }
        .onChange(of: ready) { _, nowReady in
            // A short pause so the finished map is seen before the next screen slides in.
            if nowReady, phase == .prepare { Task { try? await Task.sleep(for: .milliseconds(1100)); advance() } }
        }
        .animation(.smooth(duration: 0.3), value: state)
    }

    // MARK: Choose

    private func chooseBody(_ langs: [Lang], selected: Lang) -> some View {
        VStack(spacing: 8) {
            StepHeader(title: "Choose your mother tongue", subtitle: "Swipe to find your state.").padding(.top, 20).entrance()
                .opacity(fadingOthers ? 0 : 1)
            if langs.isEmpty {
                Text("No language found").font(.system(size: 17)).foregroundStyle(Color.nvMuted).frame(maxHeight: .infinity)
            } else {
                ZStack {
                    carousel(langs, selected: selected).opacity(carouselVisible ? 1 : 0).allowsHitTesting(carouselVisible)
                    if !carouselVisible, let l = langs.first(where: { $0.id == selected.id }) {
                        card(l, isSelected: true, matched: true).padding(.horizontal, 45)
                    }
                }
                .padding(.horizontal, -24).entrance(0.12)
            }
            Text(ModelAdvice.isExperimental(selected.id) ? statesLine(selected) + "\nExperimental" : statesLine(selected)).font(.system(size: 15)).foregroundStyle(Color.nvMuted)
                .multilineTextAlignment(.center).lineLimit(2).frame(height: 40, alignment: .top)
                .contentTransition(.opacity).animation(.smooth(duration: 0.25), value: selected.id)
                .opacity(fadingOthers ? 0 : 1)
        }
        .searchableAlways(text: $query, prompt: "Search \(Languages.all.count) languages")
        .transition(.identity)
    }

    private func carousel(_ langs: [Lang], selected: Lang) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(langs) { l in
                    card(l, isSelected: l.id == selected.id, matched: carouselVisible)
                        .containerRelativeFrame(.horizontal) { w, _ in w }
                        .id(l.id)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content.scaleEffect(phase.isIdentity ? 1 : 0.78).opacity(phase.isIdentity ? 1 : 0.4)
                        }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $current)
        .contentMargins(.horizontal, 45, for: .scrollContent)
        .sensoryFeedback(.selection, trigger: current)
        .scrollDisabled(fadingOthers)
    }

    /// `matched` is whether this card's map is the one that carries over into the download; only one view may hold that id.
    private func card(_ l: Lang, isSelected: Bool, matched: Bool) -> some View {
        VStack(spacing: 4) {
            StateProgress(language: l.id, progress: 0, sharedTilt: tilt, animated: false)
                .matchedGeometryEffect(id: matched ? "map-\(l.id)" : "card-\(l.id)", in: mapSpace)
                .frame(height: 300)
            Text(l.native).font(.system(size: 36, weight: .bold)).foregroundStyle(Color.nvInk).minimumScaleFactor(0.6).lineLimit(1)
                .opacity(fadingOthers ? 0 : 1)
            Text(l.name).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.nvMuted)
                .opacity(fadingOthers ? 0 : 1)
        }
        .frame(maxWidth: .infinity)
        .opacity(fadingOthers && !isSelected ? 0 : 1)
        .contentShape(.rect)
        .onTapGesture { withAnimation(.smooth) { current = l.id } }
    }

    private func choose(_ l: Lang) {
        settings.data.language = l.id
        // Offline needs no key. The model that reads this language best is chosen for them.
        settings.data.provider = .offline
        settings.data.pendingProvider = nil
        settings.data.offlineTier = ModelAdvice.firstTier(l.id)
        withAnimation(.smooth(duration: 0.25)) { fadingOthers = true }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.smooth(duration: 0.75)) { phase = .prepare }
            retry(settings.offlinePackage, onlyIfIdle: true)
        }
    }

    private func backToChoose() {
        // The map glides back to where it was in the carousel; the other languages come in once it has arrived.
        carouselVisible = false
        withAnimation(.smooth(duration: 0.75)) { phase = .choose }
        revealCarousel(after: 0.8)
    }

    private func revealCarousel(after delay: Double) {
        Task {
            try? await Task.sleep(for: .seconds(delay))
            withAnimation(.smooth(duration: 0.35)) {
                carouselVisible = true
                fadingOthers = false
            }
        }
    }

    // MARK: Prepare

    private func prepareBody(_ lang: Lang, package: OfflinePackage?, state: OfflineModelStore.State, ready: Bool) -> some View {
        let progress: Double = {
            switch state {
            case .downloading(let p): p
            case .verifying, .installed: 1
            default: 0
            }
        }()
        return VStack(spacing: 28) {
            Spacer(minLength: 0)
            StateProgress(language: lang.id, progress: progress, done: ready, sharedTilt: tilt)
                .matchedGeometryEffect(id: "map-\(lang.id)", in: mapSpace)
                .frame(maxWidth: 380).frame(height: 360)
            VStack(spacing: 10) {
                Text(ready ? "\(lang.name) is ready" : "Getting \(lang.name) ready")
                    .font(.system(size: 30, weight: .heavy)).tracking(-0.6).multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                Text(subtitle(state, package: package))
                    .font(.system(size: 17)).foregroundStyle(failed(state) ? Color.nvDangerText : Color.nvMuted)
                    .multilineTextAlignment(.center).contentTransition(.numericText())
            }
            .transition(.opacity.animation(.smooth(duration: 0.5).delay(0.35)))
            if showsMobileData(state) {
                Button { store.allowsCellular = true; retry(package) } label: {
                    Label("Use mobile data", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.nvAccentText)
                        .padding(.horizontal, 20).frame(height: 48)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func advance() {
        guard !advanced else { return }
        advanced = true
        next()
    }

    private func failed(_ s: OfflineModelStore.State) -> Bool { if case .failed = s { true } else { false } }

    private func showsMobileData(_ s: OfflineModelStore.State) -> Bool {
        NetworkStatus.shared.online && NetworkStatus.shared.metered && !store.allowsCellular && s != .installed
    }

    private func subtitle(_ s: OfflineModelStore.State, package: OfflinePackage?) -> String {
        let size = ByteFormat.megabytes(package?.totalBytes ?? 0)
        // The model's own name, so what is on the phone is not a mystery.
        let model = package?.tier.title ?? ""
        if !NetworkStatus.shared.online, s != .installed { return "Connect to the internet to get started." }
        switch s {
        case .installed: return "\(model) · works without internet"
        case .failed(let message): return message
        case .verifying: return "Almost there…"
        case .downloading(let p): return "\(Int(p * 100))% of \(size) · \(model)"
        case .notInstalled: return showsMobileData(s) ? "\(model) · \(size). Waiting for Wi-Fi." : "\(model) · \(size) · one time"
        }
    }

    private func retry(_ package: OfflinePackage?, onlyIfIdle: Bool = false) {
        guard let package else { return }
        let s = store.state(package)
        if onlyIfIdle {
            if case .notInstalled = s { store.download(package) } else if case .failed = s { store.cancel(package); store.download(package) }
        } else {
            store.cancel(package); store.download(package)
        }
    }

    private func statesLine(_ l: Lang) -> String {
        LanguageStates.states(l.id).map { $0.replacingOccurrences(of: "Dadra and Nagar Haveli and Daman and Diu", with: "Dadra & Daman") }.joined(separator: " · ")
    }

    private func matches(_ l: Lang) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || l.name.localizedCaseInsensitiveContains(q) || l.native.contains(q)
    }
}

// MARK: Try it

/// The moment of truth: read a sentence aloud and watch it appear, with the same glow the app uses.
struct TryItStep: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Transcriber.self) private var tr
    let next: () -> Void
    @State private var denied = false

    var body: some View {
        let lang = settings.language
        let listening = tr.status == .listening || tr.status == .connecting
        let heard = !tr.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !tr.partial.isEmpty
        let finished = !tr.isActive && tr.hasText
        ZStack(alignment: .bottom) {
            StepFrame(step: 3, showProgress: true) {
                VStack(spacing: 20) {
                    StepHeader(title: "Say it in \(lang.name)", subtitle: finished ? "That's it. It listens like this everywhere." : "Tap the mic and read this aloud.").padding(.top, 20)
                        .contentTransition(.opacity)
                        .entrance()
                    prompt(lang).entrance(0.1)
                    transcript(heard: heard, listening: listening)
                    Spacer(minLength: 0)
                    mic(listening: listening, finished: finished).entrance(0.2)
                    Spacer().frame(height: 12)
                }
                .animation(.smooth(duration: 0.4), value: finished)
            } footer: {
                if denied {
                    NvButton(title: "Open \(Platform.settingsName)") {
                        Platform.openMicrophoneSettings()
                    }
                    NvButton(title: "Skip for now", kind: .text) { finish() }
                } else if finished {
                    NvButton(title: "Continue") { finish() }
                } else {
                    NvButton(title: "Skip", kind: .text) { finish() }.opacity(listening ? 0 : 1)
                }
            }
            // The glow's own resting orb is not wanted here, so it is only in the tree while listening.
            if tr.isActive {
                StageGlow(p: 1, trace: tr.trace, theme: settings.theme, glowH: 320, oy: 250)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.6), value: tr.isActive)
        .task { await warmUp() }
        .onAppear { tr.clear() }
        .onDisappear { if tr.isActive { Task { await tr.stop() } } }
    }

    // MARK: Pieces

    private func prompt(_ lang: Lang) -> some View {
        VStack(spacing: 10) {
            Text("SAY THIS").font(.system(size: 12, weight: .bold)).tracking(1.2).foregroundStyle(Color.nvMuted)
            Text(Languages.tryPhrase(lang))
                .font(.system(size: 28, weight: .semibold)).multilineTextAlignment(.center)
                .foregroundStyle(Color.nvInk).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24).padding(.horizontal, 20)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }

    private func transcript(heard: Bool, listening: Bool) -> some View {
        Group {
            if heard {
                (Text(tr.text) + Text(tr.partial).foregroundStyle(Color.nvMuted))
                    .font(.system(size: 22, weight: .medium)).foregroundStyle(Color.nvAccentText)
                    .multilineTextAlignment(.center)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let error = tr.error {
                Text(error).font(.system(size: 15)).foregroundStyle(Color.nvDangerText).multilineTextAlignment(.center)
            } else {
                Text(listening ? "Listening…" : "Your words appear here")
                    .font(.system(size: 17)).foregroundStyle(Color.nvMuted).contentTransition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .padding(.horizontal, 8)
        .animation(.smooth(duration: 0.3), value: heard)
    }

    private func mic(listening: Bool, finished: Bool) -> some View {
        Button { toggle() } label: {
            ZStack {
                KIcon(icon: .mic, size: 46)
                    .opacity(tr.isActive || finished ? 0 : 1)
                Image(systemName: tr.isActive ? "stop.fill" : "arrow.counterclockwise")
                    .font(.system(size: 32, weight: .medium)).foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .opacity(tr.isActive || finished ? 1 : 0)
            }
            .animation(.smooth(duration: 0.2), value: tr.isActive)
            .frame(width: 88, height: 88)
                .glassEffect(.regular.tint(Color.accent600).interactive(), in: .circle)
                .scaleEffect(1 + (listening ? tr.level * 0.18 : 0))
                .animation(.smooth(duration: 0.12), value: tr.level)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: tr.isActive)
        .accessibilityLabel(tr.isActive ? "Stop" : "Start listening")
    }

    // MARK: Actions

    private func toggle() {
        if tr.isActive {
            Task { await tr.stop() }
        } else {
            tr.clear()
            Task { if await tr.start(settings) == .noMic { denied = true } }
        }
    }

    private func finish() {
        if tr.isActive { Task { await tr.stop() } }
        tr.clear()
        next()
    }

    /// Loads the model before the first tap, so listening starts at once.
    private func warmUp() async {
        guard let package = settings.offlinePackage, OfflineModelStore.shared.isInstalled(package) else { return }
        let dir = OfflineModelStore.shared.directory(package)
        if package.tier == .lite {
            LiteEngine.shared.preload(package: package, directory: dir)
        } else {
            OfflineEngine.shared.preload(package: package, language: settings.data.language, directory: dir)
        }
    }
}

// MARK: Hand

struct HandStep: View {
    @Environment(AppSettings.self) private var settings
    let next: () -> Void

    var body: some View {
        let left = settings.data.hand == .left
        StepFrame(step: 4, showProgress: true) {
            VStack(spacing: 24) {
                StepHeader(title: "Which hand do you use?", subtitle: "We keep Clear away from your thumb.").padding(.top, 20).entrance()
                ZStack {
                    HStack {
                        if left { settingsDot; Spacer(); clearDot } else { clearDot; Spacer(); settingsDot }
                    }
                    GlassOrb(size: 84)
                }
                .padding(.vertical, 40).padding(.horizontal, 28)
                .glassEffect(.regular, in: .rect(cornerRadius: 32))
                .animation(.smooth(duration: 0.7), value: left)
                .entrance(0.1)

                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        choice("Left", .left)
                        choice("Right", .right)
                    }
                }
                .entrance(0.2)
            }
        } footer: {
            NvButton(title: "Continue", action: next)
        }
    }

    private func choice(_ title: String, _ hand: Hand) -> some View {
        let on = settings.data.hand == hand
        return Button { settings.data.hand = hand } label: {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(on ? .white : Color.nvInk)
                .frame(maxWidth: .infinity).frame(height: 56)
                .contentShape(.capsule)
                .glassEffect(on ? .regular.tint(Color.accent600).interactive() : .regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .animation(.smooth(duration: 0.25), value: on)
    }

    private var clearDot: some View {
        KIcon(icon: .trash, size: 38)
            .frame(width: 60, height: 60).glassEffect(.regular.tint(Color.nvDanger.opacity(0.25)), in: .circle)
    }
    private var settingsDot: some View {
        KIcon(icon: .settings, size: 38)
            .frame(width: 60, height: 60).glassEffect(.regular, in: .circle)
    }
}

// MARK: Done

struct DoneStep: View {
    @Environment(AppSettings.self) private var settings
    @State private var burst = false
    @State private var tick = false

    var body: some View {
        let lang = settings.language
        VStack(spacing: 28) {
            Spacer()
            ZStack {
                ForEach(0..<16, id: \.self) { i in
                    let a = Double(i) / 16 * .pi * 2
                    let d = 95.0 + Double((i * 37) % 80)
                    Circle().fill([Color.accent600, Glow.peak[1], Glow.peak[0], Glow.valley[0], Color(red: 0.66, green: 0.69, blue: 1)][i % 5])
                        .frame(width: 8 + CGFloat(i % 3) * 2, height: 8 + CGFloat(i % 3) * 2)
                        .offset(x: burst ? cos(a) * d : 0, y: burst ? sin(a) * d : 0)
                        .opacity(burst ? 0 : 0.001)
                        .scaleEffect(burst ? 1.4 : 0.5)
                }
                GlassOrb(size: 128, symbol: "checkmark")
                    .symbolEffect(.bounce, value: tick)
            }
            .frame(height: 200)
            VStack(spacing: 12) {
                Text("You're all set").font(.system(size: 34, weight: .heavy)).tracking(-1)
                Text("Tap the mic and start speaking. Words appear in the middle of the screen.")
                    .font(.system(size: 17)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center).frame(maxWidth: 300)
            }
            .entrance(0.15)
            HStack(spacing: 6) {
                Text(lang.native).font(.system(size: 15, weight: .semibold))
                Text(lang.name).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Color.nvAccentText).padding(.horizontal, 18).frame(height: 40)
            .glassEffect(.regular, in: .capsule)
            .entrance(0.3)
            Spacer()
            NvButton(title: "Start transcribing") {
                settings.chooseOffline()
                withAnimation(.smooth(duration: 0.5)) { settings.data.onboarded = true }
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 8)
        .readableWidth(600)
        .background(Color.nvBg)
        .navigationBarBackButtonHidden()
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            tick.toggle()
            withAnimation(.easeOut(duration: 1.3)) { burst = true }
        }
    }
}
