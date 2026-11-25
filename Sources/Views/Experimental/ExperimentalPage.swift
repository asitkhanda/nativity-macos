import SwiftUI

/// Settings, Experimental: every new feature lives here, off until it is switched on. Each card says in plain words how well
/// the feature is expected to work for the language that is set, because these features are still being checked.
struct ExperimentalPage: View {
    @Environment(AppSettings.self) private var settings
    @State private var savedCount = TranscriptStore.shared.all().count

    var body: some View {
        @Bindable var settings = settings
        let lang = settings.language
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("These features are still being tested. They are off until you switch them on, and each one says when it may be wrong for \(lang.name).")
                    .font(.system(size: 15)).foregroundStyle(Color.nvMuted)
                    .padding(.horizontal, 4)

                NvGlassContainer(spacing: 14) {
                    VStack(spacing: 14) {
                        #if os(macOS)
                        FeatureCard(icon: .saveTranscripts, title: "Transcribe screen",
                                    blurb: "Show the Transcribe screen in the sidebar, for reading a longer talk as it happens.",
                                    isOn: Binding(get: { settings.experimental.showsTranscribe }, set: { settings.experimental.transcribeTab = $0 }), feature: nil, language: lang)
                        FeatureCard(icon: .speakers, title: "Meeting notes",
                                    blurb: "Show Meetings in the sidebar and in the menu bar, and offer to take notes when a call starts. Asks for System audio.",
                                    isOn: Binding(get: { settings.experimental.showsMeetings }, set: { settings.experimental.meetingsTab = $0 }), feature: nil, language: lang)
                        if settings.experimental.showsMeetings {
                            PushLink { MeetingSettingsPage() } label: {
                                HStack {
                                    Label("Meeting settings", systemImage: "slider.horizontal.3").font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.nvMuted)
                                }
                                .padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: .infinity)
                                .nvGlassEffect(.regular, in: .rect(cornerRadius: 22))
                            }
                            .buttonStyle(.plain)
                        }
                        FeatureCard(icon: .languageHints, title: "Type in English letters",
                                    blurb: IndicRoman.supports(lang.id)
                                        ? "Speak \(lang.name) and it is typed the way people text it, in English letters: \"main kal office jaunga\". Spellings follow rules and a word list, so a few may differ from how you would write them."
                                        : ["ne", "ur", "ks", "mai"].contains(lang.id)
                                            ? "Speak \(lang.name) and it is typed in English letters, the way people text it. For \(lang.name) this uses Apple's own speech model, on macOS 26 and later."
                                            : "For Hindi, Marathi, Gujarati, Punjabi, Bengali, Odia, Tamil, Telugu, Kannada and Malayalam, and with Apple's speech model Nepali, Urdu, Kashmiri and Maithili. \(lang.name) is not covered yet.",
                                    isOn: Binding(get: { settings.experimental.typesInEnglishLetters }, set: { settings.experimental.englishLetters = $0 }), feature: nil, language: lang)
                        #endif
                        FeatureCard(icon: .saveTranscripts, title: "Save transcripts",
                                    blurb: "Keep each recording's text on this \(Platform.device). No audio is kept.",
                                    isOn: $settings.experimental.saveTranscripts, feature: nil, language: lang)
                        FeatureCard(icon: .translation, title: "Translation",
                                    blurb: "Read saved transcripts in English, Hindi and your own language, translated on this \(Platform.device).",
                                    isOn: $settings.experimental.translation, feature: .translateToEnglish, language: lang,
                                    packs: [.translation, .translationOut])
                        MyLanguageCard(selected: settings.experimental.myLanguage)
                        FeatureCard(icon: .summary, title: "Summary",
                                    blurb: Summarizer.appleModelStatus.available ? "A short summary, written by the \(Platform.device)'s own language model." : "The key sentences of a transcript.",
                                    isOn: $settings.experimental.summary, feature: .highlights, language: lang,
                                    packs: [.writer])
                        FeatureCard(icon: .languageHints, title: "Language hints",
                                    blurb: "Notice when a transcript mixes writing systems, such as Hindi with English words.",
                                    isOn: $settings.experimental.languageHints, feature: .textLanguage, language: lang)
                        FeatureCard(icon: .speakers, title: "Speaker labels",
                                    blurb: "Tell who spoke, after a recording.",
                                    isOn: $settings.experimental.speakerLabels, feature: .speakerLabels, language: lang, packs: [.speakers])
                    }
                }

                PushLink {
                    SavedList()
                } label: {
                    HStack {
                        KIcon(icon: .savedList, size: 40).frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Saved transcripts").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                            Text(savedCount == 0 ? "None yet" : "\(savedCount) on this \(Platform.device)").font(.system(size: 14)).foregroundStyle(Color.nvMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.nvMuted)
                    }
                    .padding(18)
                    .nvGlassEffect(.regular.interactive(), in: .rect(cornerRadius: Space.card))
                    .overlay(RoundedRectangle(cornerRadius: Space.card).strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
                }
                .buttonStyle(KubaiPressStyle())
            }
            #if os(macOS)
            // This page scrolls by itself, so its first line must start below the fixed heading, which is about this tall.
            .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 32)
            #else
            .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 32)
            #endif
            .frame(maxWidth: Platform.contentWidth).frame(maxWidth: .infinity)
        }
        .background(NvBackdrop())
        .settingsListStyle()
        .macPage("Experimental")
        .onAppear { savedCount = TranscriptStore.shared.all().count }
        .task { await PackStore.shared.refreshLatest() }
    }
}

/// One feature: icon, name, one line about it, the switch, and underneath how well it is expected to work.
private struct FeatureCard: View {
    let icon: KubaiIcon
    let title: String
    let blurb: String
    @Binding var isOn: Bool
    let feature: Feature?
    let language: Lang
    var packs: [FeaturePack] = []

    var body: some View {
        let support = feature.map { Capabilities.support($0, language: language.id) }
        let blocked: Bool = {
            if case .unavailable = support { return true }
            return false
        }()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                KIcon(icon: icon, size: 44, active: isOn).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(blurb).font(.system(size: 14)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).disabled(blocked)
            }
            if let support { StatusChip(support: support) }
            ForEach(packs) { pack in
                if isOn || pack.isInstalled { PackRow(pack: pack) }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nvGlassEffect(.regular, in: .rect(cornerRadius: Space.card))
        .overlay(RoundedRectangle(cornerRadius: Space.card).strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
        .opacity(blocked ? 0.7 : 1)
        .accessibilityElement(children: .contain)
    }
}

/// "Works", "Works with limits" or "Not available" with the reason, coloured so it can be read at a glance but never by colour alone.
struct StatusChip: View {
    let support: Support

    var body: some View {
        let (icon, text, color): (String, String, Color) = {
            switch support {
            case .works: ("checkmark.circle", "Expected to work for this language", .green)
            case .partly(let r): ("exclamationmark.circle", r.message, .orange)
            case .unavailable(let r): ("minus.circle", r.message, Color.nvMuted)
            }
        }()
        Label {
            Text(text).font(.system(size: 13)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .labelStyle(.titleAndIcon)
    }
}

/// One model pack: whether it is on the phone, and the button to get it, with progress, cancel, retry and remove.
private struct PackRow: View {
    let pack: FeaturePack
    private let store = PackStore.shared
    private let network = NetworkStatus.shared
    @State private var confirmGet = false
    @State private var confirmRemove = false

    var body: some View {
        let state = store.state(pack)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: pack.isInstalled ? "checkmark.seal" : "arrow.down.circle")
                    .foregroundStyle(pack.isInstalled ? Color.green : Color.nvMuted)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(pack.title) · about \(pack.approximateMB) MB").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvInk)
                    Text(subtitle(state)).font(.system(size: 12)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
                    // What can be done with the pack, on a line of its own under its name and state.
                    actions(state).padding(.top, 6)
                }
            }
            if case .downloading(let fraction) = state {
                ProgressView(value: fraction).accessibilityLabel("Downloading \(pack.title)")
            }
        }
        .padding(.top, 2)
        .confirmationDialog("Download \(pack.title)?", isPresented: $confirmGet, titleVisibility: .visible) {
            Button("Download \(pack.approximateMB) MB") { store.get(pack) }
        } message: {
            Text(network.metered ? "You are on mobile data, so this will use about \(pack.approximateMB) MB of it." : "It is about \(pack.approximateMB) MB. Keep Nativity open until it finishes.")
        }
        .confirmationDialog("Remove \(pack.title)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { store.remove(pack) }
        } message: {
            Text("This frees about \(pack.approximateMB) MB. You can download it again later.")
        }
    }

    private func subtitle(_ state: PackStore.State) -> String {
        switch state {
        case .downloading(let f): "Downloading… \(Int(f * 100))%"
        case .failed(let message): message
        case .idle:
            if pack.isInstalled { store.updateAvailable(pack) ? "On this \(Platform.device). A newer version is available." : "On this \(Platform.device)" }
            else if !network.online { "Not on this \(Platform.device). Connect to the internet to get it." }
            else { "Not on this \(Platform.device)." }
        }
    }

    @ViewBuilder private func actions(_ state: PackStore.State) -> some View {
        HStack(spacing: 8) {
            switch state {
            case .downloading:
                Button("Cancel") { store.cancel(pack) }.buttonStyle(.bordered)
            case .failed:
                Button("Retry") { confirmGet = true }.buttonStyle(.borderedProminent)
            case .idle:
                if pack.isInstalled {
                    if store.updateAvailable(pack) {
                        Button("Update") { confirmGet = true }.buttonStyle(.borderedProminent).disabled(!network.online)
                    }
                    Button("Remove") { confirmRemove = true }.buttonStyle(.bordered).tint(.secondary)
                } else {
                    Button("Get") { confirmGet = true }.buttonStyle(.borderedProminent).disabled(!network.online)
                }
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .font(.system(size: 13, weight: .semibold))
    }
}

/// The language the person reads best. Saved transcripts get a tab in it, next to Hindi and English.
private struct MyLanguageCard: View {
    let selected: String?

    var body: some View {
        PushLink { MyLanguagePage() } label: {
            HStack(alignment: .top, spacing: 14) {
                KIcon(icon: .myLanguage, size: 44).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("My language").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(selected.map { "\(Languages.byId($0).native) · \(Languages.byId($0).name)" } ?? "Not chosen yet")
                        .font(.system(size: 14)).foregroundStyle(Color.nvMuted)
                    Text("Your mother tongue, or the language you read best. Transcripts in other languages can be read in it.")
                        .font(.system(size: 13)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.nvMuted).padding(.top, 8)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nvGlassEffect(.regular.interactive(), in: .rect(cornerRadius: Space.card))
                    .overlay(RoundedRectangle(cornerRadius: Space.card).strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(KubaiPressStyle())
    }
}

/// The 22 scheduled languages, each in its own script, to pick one from. Chosen separately from the language that is spoken
/// into the phone, because the person reading may not speak the language that was recorded.
struct MyLanguagePage: View {
    @Environment(AppSettings.self) private var settings

    private var choices: [Lang] { Languages.core.filter { IndicText.flores[$0.id] != nil } }

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
Group {
                Text("Translation covers the 22 scheduled languages. Pick the one you read best.")
                    .font(.system(size: 14)).foregroundStyle(Color.nvMuted)
            }.glassRows()
}
            Section {
Group {
                row(title: "None", subtitle: nil, id: nil)
                ForEach(choices) { l in row(title: l.native, subtitle: l.name, id: l.id) }
            }.glassRows()
}
        }
        .settingsListStyle()
        .macPage("My language")
    }

    private func row(title: String, subtitle: String?, id: String?) -> some View {
        Button {
            settings.experimental.myLanguage = id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17)).foregroundStyle(Color.nvInk)
                    if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.nvMuted) }
                }
                Spacer()
                if settings.experimental.myLanguage == id { Image(systemName: "checkmark").foregroundStyle(Color.nvAccentText) }
            }
        }
        .accessibilityAddTraits(settings.experimental.myLanguage == id ? .isSelected : [])
    }
}
