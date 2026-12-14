import SwiftUI

/// Voice typing: the few things most people touch, with a box to try it in. Everything else is one tap away on its own page, under
/// "More settings", so this page stays short however much a person has set up (a dictionary can hold hundreds of words).
struct DictationSettingsPage: View {
    @Environment(AppSettings.self) private var settings
    private let perms = MacPermissions.shared
    @State private var sample = ""

    var body: some View {
        @Bindable var settings = settings
        let missing = MacPermissions.Kind.allCases.filter { !perms.granted($0) }
        // The English dictation model row: to get, update or remove it. The picker below it shows once both models are on this Mac.
        let showModel = settings.data.language == "en"
        NvPage(title: "Voice typing") {
            NvSection(footer: "Hold the key, speak, and let go. Nativity types the words where your cursor is.") {
                NvToggleRow(symbol: "keyboard", title: "Dictate into any app", isOn: $settings.dictation.enabled)
            }

            if settings.dictation.enabled {
                // Nothing works until these are allowed, so they come first, and only while one is missing.
                if !missing.isEmpty {
                    NvSection(title: "Needs your permission") {
                        ForEach(Array(missing.enumerated()), id: \.element) { i, kind in
                            if i > 0 { NvDivider() }
                            PermissionRow(kind: kind)
                        }
                    }
                }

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

                NvSection(title: "Try it", footer: settings.data.language == "en" && Self.hasAppleSpeech
                          ? "Not happy with the words? You can switch the English speech model to Parakeet under More settings › Speech and microphone." : nil) {
                    NvTextArea(text: $sample, placeholder: "Click here, then \(settings.dictation.mode == .hold ? "hold" : "press") \(settings.dictation.triggerShort) and speak")
                }

                NvSection(title: "Clean-up", footer: Self.cleanupNote(settings.data.language)) {
                    NvToggleRow(symbol: "textformat", title: "Tidy the text", detail: "Spacing, capitals and spoken \"new line\".", isOn: $settings.dictation.tidy)
                    NvDivider()
                    NvToggleRow(symbol: "sparkles", title: "Remove ums and false starts", detail: DictationPolish.usesWriter(for: settings.data.language) || !AppleModel.status.available ? "With the English dictation model, on this Mac." : "With Apple Intelligence, on this Mac.",
                                isOn: $settings.dictation.polish, disabled: !DictationPolish.available(for: settings.data.language))
                    if showModel {
                        NvDivider()
                        DictationModelRow()
                        if FeaturePack.writer.isInstalled, AppleModel.status.available {
                            NvDivider()
                            NvPickerRow(symbol: "cpu", title: "Clean-up model", selection: $settings.dictation.cleanupEngine, options: CleanupEngine.allCases, label: { $0.name })
                        }
                    }
                    NvDivider()
                    NvToggleRow(symbol: "wand.and.stars", title: "Smart clean-up", detail: "Knows which app you are typing in and your dictionary words, and fixes misheard words. English only.",
                                isOn: Binding(get: { settings.experimental.usesSmartCleanup }, set: { settings.experimental.smartCleanup = $0 }),
                                disabled: !settings.dictation.polish || !DictationPolish.available(for: settings.data.language))
                }

                NvSection(title: "More settings") {
                    PushLink { DictionaryPage() } label: {
                        NvLinkRow(symbol: "character.book.closed", title: "Dictionary", value: Self.count(settings.dictation.dictionary.count, "entry", "entries", none: "None yet"))
                    }
                    NvDivider()
                    PushLink { TypingPage() } label: { NvLinkRow(symbol: "textformat.abc", title: "Typing") }
                    NvDivider()
                    PushLink { PillAndSoundsPage() } label: { NvLinkRow(symbol: "capsule", title: "Pill and sounds") }
                    NvDivider()
                    PushLink { SpeechAndMicrophonePage() } label: { NvLinkRow(symbol: "waveform", title: "Speech and microphone") }
                    NvDivider()
                    PushLink { PrivacyAndDataPage() } label: { NvLinkRow(symbol: "lock", title: "Privacy and data") }
                    NvDivider()
                    PushLink { PermissionsPage() } label: {
                        NvLinkRow(symbol: "hand.raised", title: "Permissions", value: missing.isEmpty ? "All allowed" : "\(missing.count) to allow")
                    }
                }
            }
        }
        .onAppear { perms.refresh() }
        .onChange(of: settings.dictation.cleanupEngine) { _, engine in DictationPolish.preferred = engine }
        // Turning Smart clean-up on starts learning from the history already here.
        .onChange(of: settings.experimental.usesSmartCleanup) { _, on in
            DictationContext.shared.seedFromHistoryIfNeeded(DictationController.shared.history, enabled: on)
        }
    }

    static func count(_ n: Int, _ one: String, _ many: String, none: String) -> String {
        n == 0 ? none : "\(n) \(n == 1 ? one : many)"
    }

    static var hasAppleSpeech: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    /// What "Type in English letters" does for the language that is set.
    static func englishLettersNote(_ lang: Lang) -> String {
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
