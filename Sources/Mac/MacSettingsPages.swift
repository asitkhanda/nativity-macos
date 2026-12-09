import SwiftUI
import UniformTypeIdentifiers

/// Voice typing: every dictation setting in one place, with a box to try it in and the permissions it needs.
struct DictationSettingsPage: View {
    @Environment(AppSettings.self) private var settings
    private let perms = MacPermissions.shared
    @State private var newHeard = ""
    @State private var newWrite = ""
    @State private var sample = ""
    @State private var showLearned = false
    @State private var transferNote: (title: String, message: String)?

    var body: some View {
        @Bindable var settings = settings
        NvPage(title: "Voice typing") {
            NvSection(footer: "Hold the key, speak, and let go. Nativity types the words where your cursor is.") {
                NvToggleRow(symbol: "keyboard", title: "Dictate into any app", isOn: $settings.dictation.enabled)
            }

            if settings.dictation.enabled {
                VStack(alignment: .leading, spacing: 10) {
                NvSection(title: "Key") {
                    NvPickerRow(symbol: "command", title: "Key", selection: $settings.dictation.trigger, options: DictationTrigger.allCases, label: { $0.name })
                    if settings.dictation.trigger == .custom {
                        NvDivider()
                        ShortcutRecorder().padding(.horizontal, 16).padding(.vertical, 12)
                    }
                    NvDivider()
                    NvPickerRow(symbol: "hand.tap", title: "Behaviour", selection: $settings.dictation.mode, options: DictationMode.allCases, label: { $0.name })
                }
                KeyConflictNotice()
                }

                NvSection(title: "Try it") {
                    NvTextArea(text: $sample, placeholder: "Click here, then \(settings.dictation.mode == .hold ? "hold" : "press") \(settings.dictation.triggerShort) and speak")
                }

                // Apple's English speech model arrived in macOS 26; before that Parakeet is the only English model, so there is nothing to pick.
                if settings.data.language == "en", Self.hasAppleSpeech {
                    NvSection(title: "English speech", footer: "Both run on this Mac with no internet. Try each on your own voice and keep the one that gets your words right.") {
                        NvPickerRow(symbol: "waveform", title: "Model", selection: $settings.dictation.englishEngine, options: EnglishModelChoice.allCases, label: { $0.name })
                    }
                    EnglishCompareCard()
                }

                MicrophoneSection()

                NvSection(title: "Clean-up", footer: Self.cleanupNote(settings.data.language)) {
                    NvToggleRow(symbol: "textformat", title: "Tidy the text", detail: "Spacing, capitals and spoken \"new line\".", isOn: $settings.dictation.tidy)
                    NvDivider()
                    NvToggleRow(symbol: "sparkles", title: "Remove ums and false starts", detail: AppleModel.status.available ? "With Apple Intelligence, on this Mac." : "With the English dictation model, on this Mac.", isOn: $settings.dictation.polish,
                                disabled: !DictationPolish.available(for: settings.data.language))
                    NvDivider()
                    DictationModelRow()
                    NvDivider()
                    NvToggleRow(symbol: "wand.and.stars", title: "Smart clean-up", detail: "Cleans every English dictation, knows which app you are typing in and your dictionary words, and fixes misheard words. Still on this Mac.",
                                isOn: Binding(get: { settings.experimental.usesSmartCleanup }, set: { settings.experimental.smartCleanup = $0 }),
                                disabled: !settings.dictation.polish || !DictationPolish.available(for: settings.data.language))
                    if settings.experimental.usesSmartCleanup {
                        NvDivider()
                        Button { showLearned = true } label: {
                            NvLinkRow(symbol: "brain", title: "What Nativity has learned", value: "\(DictationContext.shared.learnedCount) words")
                        }.buttonStyle(.plain)
                    }
                }

                NvSection(title: "Typing") {
                    NvToggleRow(symbol: "textformat.abc", title: "Type in English letters", detail: Self.englishLettersNote(settings.language),
                                isOn: Binding(get: { settings.experimental.typesInEnglishLetters }, set: { settings.experimental.englishLetters = $0 }))
                    NvDivider()
                    NvToggleRow(symbol: "space", title: "Add a space after the text", isOn: $settings.dictation.trailingSpace)
                    NvDivider()
                    NvToggleRow(symbol: "return", title: "Press Return after the text", isOn: $settings.dictation.pressReturn)
                    NvDivider()
                    NvToggleRow(symbol: "text.bubble", title: "Show words in the pill while I speak", isOn: $settings.dictation.liveText)
                    NvDivider()
                    NvToggleRow(symbol: "doc.on.clipboard", title: "Put the clipboard back afterwards", isOn: $settings.dictation.restoreClipboard)
                }

                NvSection(title: "General") {
                    NvToggleRow(symbol: "capsule", title: "Show the pill", isOn: $settings.dictation.showPill)
                    NvDivider()
                    NvToggleRow(symbol: "speaker.slash", title: "Lower the volume while I dictate", detail: "Music and videos go quiet, then come back.", isOn: $settings.dictation.lowerVolume)
                    NvDivider()
                    NvToggleRow(symbol: "speaker.wave.1", title: "Play sounds", isOn: $settings.dictation.sounds)
                    NvDivider()
                    NvToggleRow(symbol: "clock", title: "Keep a history on this Mac", isOn: $settings.dictation.keepHistory)
                }

                NvSection(title: "Dictionary", footer: "Words the speech model gets wrong. What it hears on the left is written as the right.") {
                    ForEach(settings.dictation.dictionary) { entry in
                        NvRow(title: "\(entry.heard)  →  \(entry.write)") {
                            Button { settings.dictation.dictionary.removeAll { $0.id == entry.id } } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).foregroundStyle(Color.nvMuted)
                        }
                        NvDivider(inset: 18)
                    }
                    HStack(spacing: 10) {
                        TextField("Heard as", text: $newHeard).textFieldStyle(.plain)
                        Image(systemName: "arrow.right").font(.nv(size: 11)).foregroundStyle(Color.nvMuted)
                        TextField("Write", text: $newWrite).textFieldStyle(.plain)
                        Button("Add") {
                            settings.dictation.dictionary.append(DictionaryEntry(heard: newHeard, write: newWrite))
                            newHeard = ""; newWrite = ""
                        }
                        .buttonStyle(.glass(.secondary))
                        .disabled(newHeard.trimmingCharacters(in: .whitespaces).isEmpty || newWrite.isEmpty)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 12)
                }

                NvSection(title: "Move to another Mac", footer: "Nativity keeps everything on this Mac. To carry your dictionary and what Nativity has learned to another Mac, export it here and import it there. The file has your dictionary, the names and technical words you say, and the names of the apps you dictate into. No sentences, no audio, no history.") {
                    Button { exportLearned() } label: { NvLinkRow(symbol: "square.and.arrow.up", title: "Export what Nativity has learned…") }.buttonStyle(.plain)
                    NvDivider()
                    Button { importLearned() } label: { NvLinkRow(symbol: "square.and.arrow.down", title: "Import from a file…") }.buttonStyle(.plain)
                }

                NvSection(title: "Permissions") {
                    ForEach(Array([MacPermissions.Kind.microphone, .accessibility, .inputMonitoring].enumerated()), id: \.element) { i, kind in
                        if i > 0 { NvDivider() }
                        PermissionRow(kind: kind)
                    }
                }
            }
        }
        .onAppear { perms.refresh() }
        .sheet(isPresented: $showLearned) { LearnedWordsSheet() }
        .alert(transferNote?.title ?? "", isPresented: Binding(get: { transferNote != nil }, set: { if !$0 { transferNote = nil } })) {
            Button("OK") { transferNote = nil }
        } message: { Text(transferNote?.message ?? "") }
    }

    // MARK: Moving what Nativity has learned to another Mac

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

    static var hasAppleSpeech: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    /// What "Type in English letters" does for the language that is set.
    private static func englishLettersNote(_ lang: Lang) -> String {
        if IndicRoman.supports(lang.id) {
            return "Speak \(lang.name) and it is typed the way people text it, in English letters: \"main kal office jaunga\". Spellings follow rules and a word list, so a few may differ from how you would write them."
        }
        if ["ne", "ur", "ks", "mai"].contains(lang.id) {
            return "Speak \(lang.name) and it is typed in English letters, the way people text it. For \(lang.name) this uses Apple's own speech model, on macOS 26 and later."
        }
        return "For Hindi, Marathi, Gujarati, Punjabi, Bengali, Odia, Tamil, Telugu, Kannada and Malayalam, and with Apple's speech model Nepali, Urdu, Kashmiri and Maithili. \(lang.name) is not covered yet."
    }

    private static func cleanupNote(_ language: String) -> String {
        let base = "Clean-up is separate from dictation: switch it off for the raw text. It never changes what you meant."
        if let why = DictationPolish.unavailableReason(for: language) { return why + " " + base }
        return base
    }
}

/// Settings, Dictation: which microphone to record from.
private struct MicrophoneSection: View {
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
