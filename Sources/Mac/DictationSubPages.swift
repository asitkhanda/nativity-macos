import SwiftUI
import UniformTypeIdentifiers

// The pages behind "More settings" on Voice typing. Each holds one kind of setting, so the main page stays short.

// MARK: Dictionary

/// Words the speech model gets wrong. A dictionary can hold hundreds, so it has a page of its own: add at the top, newest first,
/// and a search once there are enough to need one.
struct DictionaryPage: View {
    @Environment(AppSettings.self) private var settings
    @State private var newHeard = ""
    @State private var newWrite = ""
    @State private var search = ""
    /// A page of this many is plenty to look at; the search finds the rest.
    private static let shown = 150

    var body: some View {
        let all = Array(settings.dictation.dictionary.reversed())
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let matches = query.isEmpty ? all : all.filter { $0.heard.lowercased().contains(query) || $0.write.lowercased().contains(query) }
        NvPage(title: "Dictionary", subtitle: DictationSettingsPage.count(all.count, "entry", "entries", none: "")) {
            NvSection(title: "Add a word", footer: "Words the speech model gets wrong. What it hears on the left is written as the right.") {
                HStack(spacing: 10) {
                    TextField("Heard as", text: $newHeard).textFieldStyle(.plain).onSubmit(add)
                    Image(systemName: "arrow.right").font(.nv(size: 11)).foregroundStyle(Color.nvMuted)
                    TextField("Write", text: $newWrite).textFieldStyle(.plain).onSubmit(add)
                    Button("Add", action: add)
                        .buttonStyle(.glass(.secondary))
                        .disabled(newHeard.trimmingCharacters(in: .whitespaces).isEmpty || newWrite.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
            }

            NvSection(title: "Your words", footer: matches.count > Self.shown ? "Showing the newest \(Self.shown) of \(matches.count). Search to find the others." : nil) {
                if all.isEmpty {
                    NvRow(title: "Nothing here yet", detail: "Words you add appear here, newest first.")
                } else {
                    if all.count > 8 {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                            TextField("Search your words", text: $search).textFieldStyle(.plain)
                            if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.nvMuted) }
                        }
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        NvDivider(inset: 18)
                    }
                    if matches.isEmpty {
                        NvRow(title: "No match", detail: "Nothing in your dictionary has that in it.")
                    }
                    ForEach(matches.prefix(Self.shown)) { entry in
                        NvRow(title: "\(entry.heard)  →  \(entry.write)") {
                            Button { settings.dictation.dictionary.removeAll { $0.id == entry.id } } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).foregroundStyle(Color.nvMuted)
                        }
                        NvDivider(inset: 18)
                    }
                }
            }
        }
    }

    /// Adds a word, or changes what it is written as if it is already there.
    private func add() {
        let heard = newHeard.trimmingCharacters(in: .whitespaces), write = newWrite.trimmingCharacters(in: .whitespaces)
        guard !heard.isEmpty, !write.isEmpty else { return }
        if let i = settings.dictation.dictionary.firstIndex(where: { $0.heard.lowercased() == heard.lowercased() }) {
            settings.dictation.dictionary[i].write = write
        } else {
            settings.dictation.dictionary.append(DictionaryEntry(heard: heard, write: write))
        }
        newHeard = ""; newWrite = ""
    }
}

// MARK: Typing

struct TypingPage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        NvPage(title: "Typing") {
            NvSection {
                NvToggleRow(symbol: "textformat.abc", title: "Type in English letters", detail: DictationSettingsPage.englishLettersNote(settings.language),
                            isOn: Binding(get: { settings.experimental.typesInEnglishLetters }, set: { settings.experimental.englishLetters = $0 }))
                NvDivider()
                NvToggleRow(symbol: "space", title: "Add a space after the text", isOn: $settings.dictation.trailingSpace)
                NvDivider()
                NvToggleRow(symbol: "return", title: "Press Return after the text", isOn: $settings.dictation.pressReturn)
                NvDivider()
                NvToggleRow(symbol: "doc.on.clipboard", title: "Put the clipboard back afterwards", isOn: $settings.dictation.restoreClipboard)
            }
        }
    }
}

// MARK: Pill and sounds

struct PillAndSoundsPage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        NvPage(title: "Pill and sounds") {
            NvSection(title: "The pill", footer: "The pill is the small bar at the bottom of the screen while you dictate.") {
                NvToggleRow(symbol: "capsule", title: "Show the pill", isOn: $settings.dictation.showPill)
                NvDivider()
                NvToggleRow(symbol: "text.bubble", title: "Show words in the pill while I speak",
                            detail: "A quick draft of what you are saying, in English. The text that is typed is read again when you let go. In other languages the words appear when you let go.",
                            isOn: $settings.dictation.liveText, disabled: !settings.dictation.showPill)
            }
            NvSection(title: "Sound") {
                NvToggleRow(symbol: "speaker.slash", title: "Lower the volume while I dictate", detail: "Music and videos go quiet, then come back.", isOn: $settings.dictation.lowerVolume)
                NvDivider()
                NvToggleRow(symbol: "speaker.wave.1", title: "Play sounds", isOn: $settings.dictation.sounds)
            }
        }
    }
}

// MARK: Speech and microphone

struct SpeechAndMicrophonePage: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        NvPage(title: "Speech and microphone") {
            if settings.data.language == "en" {
                NvSection(title: "English speech", footer: "Cohere Nano is the default: Nativity downloads it by itself (\(FeaturePack.cohere.approximateMB) MB) and it runs on this Mac with no internet. Apple's model needs macOS 26, and Parakeet (\(FeaturePack.parakeet.approximateMB) MB) is another open model; neither is downloaded unless you choose it. The test below lets you hear them on your own voice.") {
                    NvPickerRow(symbol: "waveform", title: "Model", selection: $settings.dictation.englishEngine, options: EnglishModelChoice.allCases.filter { $0 != .apple || DictationSettingsPage.hasAppleSpeech || settings.dictation.englishEngine == .apple }, label: { $0.name })
                    NvDivider()
                    DictationModelRow(pack: settings.dictation.englishEngine == .parakeet ? .parakeet : .cohere)
                }
                if DictationSettingsPage.hasAppleSpeech { EnglishCompareCard() }
            }
            MicrophoneSection()
        }
    }
}

/// Which microphone to record from.
struct MicrophoneSection: View {
    @Environment(AppSettings.self) private var settings
    @State private var devices: [AudioCapture.Microphone] = []

    private struct Choice: Hashable { let id: String; let name: String }

    private var choices: [Choice] {
        let builtIn = devices.first { $0.builtIn }
        var list = [Choice(id: "builtin", name: builtIn?.name ?? "Built-in microphone")]
        list += devices.filter { !$0.builtIn }.map { Choice(id: $0.id, name: $0.name + ($0.bluetooth ? " (Bluetooth)" : "")) }
        list.append(Choice(id: "default", name: "System default" + (AudioCapture.systemDefaultName.map { " (\($0))" } ?? "")))
        return list
    }

    var body: some View {
        @Bindable var settings = settings
        // Settings saved while there was an "Automatic" choice read as the built-in microphone.
        let saved = settings.dictation.microphone == "auto" ? "builtin" : settings.dictation.microphone
        let current = choices.first { $0.id == saved } ?? Choice(id: saved, name: "Not connected")
        NvSection(title: "Microphone", footer: "Nativity records from your Mac's own microphone unless you choose another. A Bluetooth speaker or headset that is recorded from drops to low-quality call sound, with lowered volume, until it is let go.") {
            NvPickerRow(symbol: "mic", title: "Record from", selection: Binding(get: { current }, set: { settings.dictation.microphone = $0.id }), options: choices, label: { $0.name })
        }
        .onAppear { devices = AudioCapture.microphones() }
    }
}

// MARK: Privacy and data

/// What Nativity keeps on this Mac, and how to carry it to another one.
struct PrivacyAndDataPage: View {
    @Environment(AppSettings.self) private var settings
    @State private var showLearned = false
    @State private var transferNote: (title: String, message: String)?

    var body: some View {
        @Bindable var settings = settings
        NvPage(title: "Privacy and data") {
            NvSection(footer: "Everything stays on this Mac. Nothing you say, type or save is sent anywhere. Nativity learns names and technical words from your English dictation, starting with the history already on this Mac.") {
                NvToggleRow(symbol: "clock", title: "Keep a history on this Mac", isOn: $settings.dictation.keepHistory)
                if settings.experimental.usesSmartCleanup {
                    NvDivider()
                    Button { showLearned = true } label: {
                        NvLinkRow(symbol: "brain", title: "What Nativity has learned", value: DictationSettingsPage.count(DictationContext.shared.learnedCount, "word", "words", none: "Nothing yet"))
                    }.buttonStyle(.plain)
                }
            }

            NvSection(title: "Move to another Mac", footer: "To carry your dictionary and what Nativity has learned to another Mac, export it here and import it there. The file has your dictionary, the names and technical words you say, and the names of the apps you dictate into. No sentences, no audio, no history.") {
                Button { exportLearned() } label: { NvLinkRow(symbol: "square.and.arrow.up", title: "Export what Nativity has learned…") }.buttonStyle(.plain)
                NvDivider()
                Button { importLearned() } label: { NvLinkRow(symbol: "square.and.arrow.down", title: "Import from a file…") }.buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showLearned) { LearnedWordsSheet() }
        .alert(transferNote?.title ?? "", isPresented: Binding(get: { transferNote != nil }, set: { if !$0 { transferNote = nil } })) {
            Button("OK") { transferNote = nil }
        } message: { Text(transferNote?.message ?? "") }
    }

    private func exportLearned() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Nativity learned \(Date.now.formatted(.iso8601.year().month().day())).json"
        panel.message = "Choose where to save what Nativity has learned."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try DictationContext.shared.exportBundle(dictionary: settings.dictation.dictionary).encoded().write(to: url, options: .atomic)
            transferNote = ("Saved", "Copy that file to your other Mac, then choose Import from a file there.")
        } catch {
            transferNote = ("Could not save", error.localizedDescription)
        }
    }

    private func importLearned() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a file Nativity saved on another Mac."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let bundle = try LearnedBundle.decode(data)
            var dictionary = settings.dictation.dictionary
            let added = DictationContext.shared.merge(bundle, dictionary: &dictionary)
            settings.dictation.dictionary = dictionary
            var parts: [String] = []
            if added.words > 0 { parts.append("\(added.words) word\(added.words == 1 ? "" : "s")") }
            if added.apps > 0 { parts.append("\(added.apps) app\(added.apps == 1 ? "" : "s")") }
            if added.dictionary > 0 { parts.append("\(added.dictionary) dictionary entr\(added.dictionary == 1 ? "y" : "ies")") }
            var message = parts.isEmpty ? "Nothing new: this Mac already has it all." : "Added " + parts.joined(separator: ", ") + "."
            if added.skipped > 0 { message += " \(added.skipped) dictionary entr\(added.skipped == 1 ? "y was" : "ies were") left as you have them." }
            transferNote = ("Imported", message)
        } catch {
            transferNote = ("Could not import", error.localizedDescription)
        }
    }
}

// MARK: Permissions

struct PermissionsPage: View {
    private let perms = MacPermissions.shared

    var body: some View {
        NvPage(title: "Permissions") {
            NvSection(footer: "Nativity needs all three to type what you say into other apps.") {
                ForEach(Array(MacPermissions.Kind.allCases.enumerated()), id: \.element) { i, kind in
                    if i > 0 { NvDivider() }
                    PermissionRow(kind: kind)
                }
            }
        }
        .onAppear { perms.refresh() }
    }
}
