import SwiftUI

/// Voice typing: every dictation setting in one place, with a box to try it in and the permissions it needs.
struct DictationSettingsPage: View {
    @Environment(AppSettings.self) private var settings
    private let perms = MacPermissions.shared
    @State private var newHeard = ""
    @State private var newWrite = ""
    @State private var sample = ""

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
                    NvDivider()
                    NvPickerRow(symbol: "hand.tap", title: "Behaviour", selection: $settings.dictation.mode, options: DictationMode.allCases, label: { $0.name })
                }
                KeyConflictNotice()
                }

                NvSection(title: "Try it") {
                    NvTextArea(text: $sample, placeholder: "Click here, then \(settings.dictation.mode == .hold ? "hold" : "press") \(settings.dictation.trigger.short) and speak")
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
                    NvToggleRow(symbol: "sparkles", title: "Remove ums and false starts", detail: Summarizer.appleModelStatus.available ? "With Apple Intelligence, on this Mac." : "With the English notes model, on this Mac.", isOn: $settings.dictation.polish,
                                disabled: !DictationPolish.available(for: settings.data.language))
                }

                NvSection(title: "Typing") {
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
                        Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(Color.nvMuted)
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

                NvSection(title: "Permissions") {
                    ForEach(Array([MacPermissions.Kind.microphone, .accessibility, .inputMonitoring].enumerated()), id: \.element) { i, kind in
                        if i > 0 { NvDivider() }
                        PermissionRow(kind: kind)
                    }
                }
            }
        }
        .onAppear { perms.refresh() }
    }

    static var hasAppleSpeech: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    private static func cleanupNote(_ language: String) -> String {
        let base = "Clean-up is separate from dictation: switch it off for the raw text. It never changes what you meant."
        if let why = DictationPolish.unavailableReason(for: language) { return why + " " + base }
        return base
    }
}

/// Settings, Meetings.
struct MeetingSettingsPage: View {
    @Environment(AppSettings.self) private var settings
    private let perms = MacPermissions.shared

    var body: some View {
        @Bindable var settings = settings
        NvPage(title: "Meetings") {
            NvSection(footer: "Nativity notices when Zoom, Teams, Meet, FaceTime and others start using the microphone. Nothing is recorded until you say yes.") {
                NvToggleRow(symbol: "bell", title: "Offer to take notes when a call starts", isOn: $settings.meetings.detectCalls)
            }
            NvSection(title: "Listen to", footer: settings.meetings.microphone && settings.meetings.systemAudio ? "Use headphones. On speakers the microphone hears the call a second time." : nil) {
                NvToggleRow(symbol: "mic", title: "Microphone", isOn: $settings.meetings.microphone)
                NvDivider()
                NvToggleRow(symbol: "speaker.wave.2", title: "The Mac's sound", detail: "The other people on the call.", isOn: $settings.meetings.systemAudio)
            }
            NvSection(title: "Notes") {
                NvToggleRow(symbol: "text.badge.checkmark", title: "Write the notes when the meeting ends", isOn: $settings.meetings.autoSummary)
                NvDivider()
                NvToggleRow(symbol: "timer", title: "Show the floating timer", isOn: $settings.meetings.showPill)
                NvDivider()
                NvToggleRow(symbol: "calendar", title: "Name meetings from my calendar", isOn: $settings.meetings.useCalendar)
                    .onChange(of: settings.meetings.useCalendar) { _, on in if on { perms.request(.calendar) } }
            }
            NvSection(title: "Permissions") {
                PermissionRow(kind: .microphone)
                NvDivider()
                SystemAudioRow()
                NvDivider()
                PermissionRow(kind: .calendar)
            }
        }
        .onAppear { perms.refresh() }
    }
}

/// System audio cannot be checked without listening, so this row tests it: play something and it says what it heard.
struct SystemAudioRow: View {
    private let perms = MacPermissions.shared
    @State private var testing = false
    @State private var heard: Bool?

    var body: some View {
        NvRow(symbol: "speaker.wave.2", title: "System audio",
              detail: testing ? "Play something on your Mac…" : (heard == false ? "Nothing heard. Allow it in Privacy & Security, then try again." : MacPermissions.Kind.systemAudio.reason)) {
            if testing {
                ProgressView().controlSize(.small)
            } else {
                HStack(spacing: 8) {
                    if perms.systemAudio { Label("Heard", systemImage: "checkmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.green) }
                    Button(perms.systemAudio ? "Test again" : "Test") {
                        testing = true; heard = nil
                        Task { heard = await SystemAudioProbe.run(); testing = false }
                    }
                    .buttonStyle(.glass(perms.systemAudio ? .secondary : .primary))
                    if heard == false { Button("Open") { perms.open(.systemAudio) }.buttonStyle(.glass(.secondary)) }
                }
            }
        }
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
