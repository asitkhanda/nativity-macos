import AVFoundation
import SwiftUI

/// The steps of the Mac's first run, in the order they are shown.
enum MacStep: Int, CaseIterable, Identifiable {
    case language, permissions, key, tryIt, done
    var id: Int { rawValue }
}

/// The first-run flow for the Mac. Nativity on the Mac is voice typing, so the flow does one thing: get your voice typing into any app.
/// One calm column at a time, built for a keyboard (Return continues, Escape goes back): the language, the permissions macOS makes
/// you grant by hand (with their live state), the key to hold, and one try. Nothing about transcripts or meetings: those are
/// experimental and stay out of the way until switched on.
struct OnboardingFlow: View {
    @Environment(AppSettings.self) private var settings
    @State private var step: MacStep?
    private let dictation = DictationController.shared

    var body: some View {
        ZStack {
            NvBackdrop()
            if let current = step {
                VStack(spacing: 0) {
                    StepProgress(step: current.rawValue + 1, total: MacStep.allCases.count).padding(.top, 22)
                    Group {
                        switch current {
                        case .language: LanguagePane(next: { go(.permissions) })
                        case .permissions: PermissionsPane(back: { go(.language) }, next: { go(.key) })
                        case .key: KeyPane(back: { go(.permissions) }, next: { go(.tryIt) })
                        case .tryIt: DictationPane(back: { go(.key) }, next: { go(.done) })
                        case .done: DonePane(back: { go(.tryIt) })
                        }
                    }
                    .id(current)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .transition(.opacity)
            } else {
                MacWelcome { go(.language) }.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.4), value: step)
        .onChange(of: step) { _, new in dictation.preview = new == .key || new == .tryIt }
        .onDisappear { dictation.preview = false }
    }

    private func go(_ s: MacStep) { step = s }

    #if DEBUG
    // `-step 0...4` opens that step straight away, for checking it.
    private static var debugStep: MacStep? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "-step"), i + 1 < a.count, let n = Int(a[i + 1]) else { return nil }
        return MacStep(rawValue: n)
    }
    init() { _step = State(initialValue: Self.debugStep) }
    #endif
}

// MARK: Shared pane chrome

/// A step: a centred title and a line under it, the content, and the buttons below. Return continues, Escape goes back.
private struct Pane<Content: View>: View {
    let title: String
    let subtitle: String
    var back: (() -> Void)?
    var primary: String = "Continue"
    var primaryEnabled = true
    var secondary: (String, () -> Void)?
    var width: CGFloat = 520
    let next: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 26) {
                    StepHeader(title: title, subtitle: subtitle, center: true).entrance()
                    content
                }
                .padding(.horizontal, 40).padding(.top, 28).padding(.bottom, 28)
                .frame(maxWidth: width + 80)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .nvSoftScrollEdge(for: .bottom)
            HStack(spacing: 14) {
                if let back { Button { back() } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(.glass(.secondary)).keyboardShortcut(.cancelAction) }
                Spacer()
                if let secondary { Button(secondary.0, action: secondary.1).buttonStyle(.glass(.secondary)) }
                Button(primary, action: next).buttonStyle(.nv(.primary)).frame(width: 190)
                    .keyboardShortcut(.defaultAction).disabled(!primaryEnabled)
            }
            .padding(.horizontal, 40).padding(.vertical, 20)
        }
    }
}

// MARK: Welcome

private struct MacWelcome: View {
    let next: () -> Void
    @State private var start = Date()
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 24) {
                Spacer()
                GlassOrb(size: 64)
                VStack(alignment: .leading, spacing: 16) {
                    Text("Speak. Nativity types.").font(.nv(size: 44, weight: .heavy)).tracking(-1.4)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Voice typing for English and 22 Indian languages.")
                        .font(.nv(size: 17)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
                }
                NvSection {
                    NvRow(symbol: "mic", title: "Hold a key and speak", detail: "Let go when you are done.")
                    NvDivider()
                    NvRow(symbol: "text.cursor", title: "Words appear in any app", detail: "Wherever your cursor is.")
                    NvDivider()
                    NvRow(symbol: "lock.shield", title: "Private, and works offline", detail: "No account. Nothing leaves your Mac.")
                }
                .frame(maxWidth: 440)
                VStack(alignment: .leading, spacing: 12) {
                    Button("Get started", action: next).buttonStyle(.nv(.primary)).frame(width: 200).keyboardShortcut(.defaultAction)
                    Text("About two minutes").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                }
                Spacer()
            }
            .padding(.horizontal, 64)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(appeared ? 1 : 0).offset(y: appeared ? 0 : 14)

            ZStack {
                FloatingWords(start: start, height: 620)
                VStack(spacing: 0) {
                    Spacer()
                    IndiaHero().frame(height: 430)
                    LetterRibbon(start: start).padding(.top, 4).padding(.horizontal, 24)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity)
            .opacity(appeared ? 1 : 0)
        }
        .onAppear { withAnimation(.smooth(duration: 0.8)) { appeared = true } }
    }
}

// MARK: Language

private struct LanguagePane: View {
    let next: () -> Void
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var selection: String?
    private let store = OfflineModelStore.shared

    var body: some View {
        let langs = Languages.all.filter(matches)
        let lang = Languages.byId(selection ?? settings.data.language)
        Pane(title: "What do you speak?", subtitle: "Pick your main language. Nativity types one language at a time; switch any time from the menu bar or Settings.", primary: "Continue", width: 680, next: choose) {
            HStack(alignment: .top, spacing: 28) {
                VStack(spacing: 14) {
                    StateProgress(language: lang.id, progress: 1, sharedTilt: nil, animated: false)
                        .frame(width: 240, height: 230).id(lang.id).transition(.opacity)
                    VStack(spacing: 4) {
                        Text(lang.native).font(.nv(size: 30, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
                        if let package = OfflineCatalog.shared.package(ModelAdvice.firstTier(lang.id), language: lang.id) {
                            Text("\(ByteFormat.megabytes(package.totalBytes)) · works offline").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                        }
                    }
                }
                .frame(width: 260)
                .animation(.smooth(duration: 0.3), value: lang.id)

                VStack(spacing: 12) {
                    NvSearchBar(text: $query, prompt: "Search \(Languages.all.count) languages", autofocus: true, onSubmit: choose)
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(langs) { l in
                                    Button { selection = l.id } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text(l.native).font(.nv(size: 17, weight: .semibold))
                                            Text(l.name).font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                                            Spacer()
                                            if selection == l.id { Image(systemName: "checkmark").font(.nv(size: 13, weight: .bold)).foregroundStyle(Color.nvAccentText) }
                                        }
                                        .padding(.horizontal, 14).frame(height: 42)
                                        .background(selection == l.id ? Color.nvTint : Color.clear, in: .rect(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selection == l.id ? Color.accent600.opacity(0.7) : Color.clear, lineWidth: 1.5))
                                        .contentShape(.rect(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain).id(l.id)
                                }
                            }
                            .padding(8)
                        }
                        .scrollIndicators(.hidden)
                        .onAppear { proxy.scrollTo(selection ?? settings.data.language, anchor: .center) }
                        .onChange(of: selection) { _, id in if let id { withAnimation(.smooth(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) } } }
                        .onKeyPress(.downArrow) { move(1, in: langs); return .handled }
                        .onKeyPress(.upArrow) { move(-1, in: langs); return .handled }
                    }
                    .frame(height: 300).clipShape(.rect(cornerRadius: Space.card)).nvCard()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear { selection = settings.data.language }
        .onChange(of: selection) { _, id in if let id { settings.data.language = id } }
        .onChange(of: query) { _, _ in if let first = Languages.all.first(where: matches) { selection = first.id } }
    }

    private func move(_ delta: Int, in langs: [Lang]) {
        guard let i = langs.firstIndex(where: { $0.id == selection }) else { selection = langs.first?.id; return }
        selection = langs[max(0, min(langs.count - 1, i + delta))].id
    }

    private func choose() {
        let l = Languages.byId(selection ?? settings.data.language)
        settings.data.language = l.id
        // Offline needs no account. The model that reads this language best is chosen, and it downloads while the rest is set up.
        settings.data.provider = .offline
        settings.data.pendingProvider = nil
        settings.data.offlineTier = ModelAdvice.firstTier(l.id)
        if let package = settings.offlinePackage {
            switch store.state(package) {
            case .notInstalled: store.download(package)
            case .failed: store.cancel(package); store.download(package)
            default: break
            }
        }
        next()
    }

    private func matches(_ l: Lang) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || l.name.localizedCaseInsensitiveContains(q) || l.native.contains(q)
    }
}

/// The language model keeps downloading while the later steps are done, so its progress stays in view at the foot of each.
private struct ModelChip: View {
    @Environment(AppSettings.self) private var settings
    private let store = OfflineModelStore.shared

    var body: some View {
        if let package = settings.offlinePackage {
            let lang = settings.language
            Group {
                switch store.state(package) {
                case .installed: Label("\(lang.name) is ready", systemImage: "checkmark.circle.fill").foregroundStyle(Color.green)
                case .downloading(let p): HStack(spacing: 8) { ProgressView(value: p).frame(width: 90).tint(Color.accent600); Text("Getting \(lang.name) ready · \(Int(p * 100))%") }.foregroundStyle(Color.nvMuted)
                case .failed: Label("Download paused", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.nvDangerText)
                case .verifying: Text("Almost there…").foregroundStyle(Color.nvMuted)
                case .notInstalled: Text("Waiting to download \(lang.name)").foregroundStyle(Color.nvMuted)
                }
            }
            .font(.nv(size: 12, weight: .medium))
        }
    }
}

// MARK: Permissions

private struct PermissionsPane: View {
    let back: () -> Void
    let next: () -> Void
    private let perms = MacPermissions.shared

    var body: some View {
        Pane(title: "Three permissions, once", subtitle: "macOS asks you to allow each of these by hand. Nativity listens only while you hold the key, and nothing leaves your Mac.",
             back: back, primary: perms.dictationReady ? "Continue" : "Continue anyway", next: next) {
            NvSection {
                ForEach(Array([MacPermissions.Kind.microphone, .accessibility, .inputMonitoring].enumerated()), id: \.element) { i, kind in
                    if i > 0 { NvDivider() }
                    PermissionRow(kind: kind)
                }
            }
            .entrance(0.1)

            if perms.dictationReady {
                Label("All set", systemImage: "checkmark.seal.fill").foregroundStyle(Color.green).font(.nv(size: 14, weight: .semibold))
            } else {
                VStack(spacing: 12) {
                    Text("Click Allow, then switch Nativity on in the list that opens. This page ticks each one off when you come back.")
                        .font(.nv(size: 13)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                    if perms.accessibility && perms.microphone && !perms.inputMonitoring {
                        Button("Restart Nativity") { Platform.relaunch() }.buttonStyle(.glass(.secondary))
                    }
                }
            }
            ModelChip()
        }
        .task { while !Task.isCancelled { perms.refresh(); try? await Task.sleep(for: .seconds(1)) } }
    }
}

// MARK: Dictation

private struct KeyPane: View {
    let back: () -> Void
    let next: () -> Void
    @Environment(AppSettings.self) private var settings
    private let dictation = DictationController.shared

    var body: some View {
        @Bindable var settings = settings
        let d = settings.dictation
        let listening: Bool = { if case .listening = dictation.phase { true } else { false } }()
        Pane(title: "Choose your key", subtitle: "Hold it to talk and let go to type. Tap it twice to keep listening hands-free, and press it again to finish.",
             back: back, primaryEnabled: !(d.trigger == .custom && d.shortcut == nil), next: next) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(DictationTrigger.allCases) { t in
                    Button { settings.dictation.trigger = t } label: {
                        VStack(spacing: 12) {
                            KeyCap(label: t == .custom ? (d.shortcut?.label ?? "+") : t.short, size: 48, pressed: d.trigger == t && listening)
                            Text(t.name).font(.nv(size: 12, weight: .medium)).foregroundStyle(Color.nvInk).multilineTextAlignment(.center).lineLimit(2)
                            if t == .fn { Text("Recommended").font(.nv(size: 11, weight: .semibold)).foregroundStyle(Color.nvAccentText) }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(d.trigger == t ? Color.nvTint : Color.clear, in: .rect(cornerRadius: Space.card))
                        .overlay(RoundedRectangle(cornerRadius: Space.card).strokeBorder(d.trigger == t ? Color.accent600 : Color.nvLine.opacity(0.7), lineWidth: d.trigger == t ? 1.5 : 1))
                        .contentShape(.rect(cornerRadius: Space.card))
                    }
                    .buttonStyle(.plain)
                }
            }
            .entrance(0.08)

            // Their own combination: recorded here and checked against macOS's shortcuts before it is accepted.
            if d.trigger == .custom { ShortcutRecorder().entrance(0.04) }

            // The Globe key and macOS Dictation both want fn too. This is where they are settled, with one click, before the first try.
            KeyConflictNotice()

            Text("Nativity always records from your Mac's own microphone, so Bluetooth speakers and headphones keep their full sound. You can change it later in Voice typing.")
                .font(.nv(size: 12)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center).entrance(0.16)
        }
    }
}

private struct DictationPane: View {
    let back: () -> Void
    let next: () -> Void
    @Environment(AppSettings.self) private var settings
    private let dictation = DictationController.shared
    private let perms = MacPermissions.shared
    private let store = OfflineModelStore.shared
    @State private var sample = ""

    var body: some View {
        @Bindable var settings = settings
        let d = settings.dictation
        let lang = settings.language
        let worked = !sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let listening: Bool = { if case .listening = dictation.phase { true } else { false } }()
        Pane(title: "Now try it", subtitle: "Click in the box, \(d.mode == .hold ? "hold" : "press") \(d.triggerShort), say the line below, and let go. This is exactly how it works in every other app.",
             back: back, secondary: worked ? nil : ("Skip", next), next: next) {
            VStack(spacing: 14) {
                Text("\(d.mode == .hold ? "Hold" : "Press") \(d.triggerShort) and say").font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
                Text(Languages.tryPhrase(lang)).font(.nv(size: 22, weight: .semibold)).foregroundStyle(Color.nvAccentText).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                NvTextArea(text: $sample, placeholder: "Click here first", minHeight: 76, font: 17, centered: true)
                    .nvCard()
                    .overlay(RoundedRectangle(cornerRadius: Space.card).strokeBorder(worked ? Color.green : Color.clear, lineWidth: 2))
                status(worked: worked)
                ModelChip()
            }
            .entrance(0.16)
        }
        .onAppear { perms.refresh() }
    }

    @ViewBuilder private func status(worked: Bool) -> some View {
        let ready = settings.isReady(.offline)
        if worked {
            Label("That's it. It works in every app.", systemImage: "checkmark.circle.fill").foregroundStyle(Color.green).font(.nv(size: 14, weight: .semibold))
        } else if !perms.dictationReady {
            Text("Go back and allow the permissions first.").font(.nv(size: 13)).foregroundStyle(Color.nvDangerText)
        } else if !dictation.hotkeyActive {
            VStack(spacing: 10) {
                Text("Waiting for macOS to let Nativity watch the key…").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                Button("Restart Nativity") { Platform.relaunch() }.buttonStyle(.glass(.secondary))
            }
        } else if !ready {
            Text("You can try it as soon as \(settings.language.name) has finished downloading.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
        } else if case .failed(let message) = dictation.phase {
            Text(message).font(.nv(size: 13)).foregroundStyle(Color.nvDangerText)
        }
    }
}

// MARK: Done

private struct DonePane: View {
    let back: () -> Void
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let d = settings.dictation
        Pane(title: "You're all set", subtitle: "Nativity lives in your menu bar, so it is there in every app.", back: back, primary: "Start using Nativity", next: finish) {
            NvSection {
                NvRow(symbol: "mic", title: d.mode == .hold ? "Hold \(d.triggerShort), speak, let go" : "Press \(d.triggerShort) to start and again to stop",
                      detail: "The words are typed wherever your cursor is.")
                NvDivider()
                NvRow(symbol: "hand.tap", title: "Tap \(d.triggerShort) twice for hands-free", detail: "Talk as long as you like. Press \(d.triggerShort) again, or the ✕ on the pill, to finish.")
                NvDivider()
                NvRow(symbol: "command", title: "Changed your mind?", detail: "Press Escape while it listens and nothing is typed.")
                NvDivider()
                NvRow(symbol: "globe", title: "Switch language from the menu bar", detail: "Everything else is in the Nativity window.")
            }
            .entrance(0.1)
            HStack(spacing: 6) {
                Text(settings.language.native).font(.nv(size: 15, weight: .semibold))
                if settings.language.name != settings.language.native { Text(settings.language.name).font(.nv(size: 15, weight: .semibold)) }
            }
            .foregroundStyle(Color.nvAccentText).padding(.horizontal, 18).frame(height: 40).nvGlassEffect(.regular, in: .capsule)
        }
    }

    private func finish() {
        settings.chooseOffline()
        withAnimation(.smooth(duration: 0.5)) { settings.data.onboarded = true }
    }
}

/// Shared chrome for onboarding steps: the progress bars in the title area and the footer pinned above the keyboard.
struct StepFrame<Content: View, Footer: View>: View {
    let step: Int
    let showProgress: Bool
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        content
            .padding(.horizontal, 24)
            .readableWidth()
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.nvBg)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) { footer }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                    .readableWidth()
                    .background(Color.nvBg)
            }
            .inlineNavTitle()
            .toolbar { if showProgress { ToolbarItem(placement: .principal) { StepProgress(step: step) } } }
    }
}

