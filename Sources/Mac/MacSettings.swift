import CoreGraphics
import Foundation

/// The key that is held to dictate: Fn / Globe, or a combination the person records.
enum DictationTrigger: String, Codable, CaseIterable, Identifiable {
    case fn
    /// A key combination the person records, kept in `DictationSettings.shortcut`.
    case custom
    var id: String { rawValue }

    /// Settings saved when the modifier keys (Right Option, Right Command, Control…) could be chosen alone still load: such a
    /// value reads as Fn, and everything else that was saved stays.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = DictationTrigger(rawValue: raw) ?? .fn
    }

    var name: String {
        switch self {
        case .fn: "Fn / Globe"
        case .custom: "Custom shortcut"
        }
    }
    var short: String {
        switch self {
        case .fn: "fn"
        case .custom: "⌨"
        }
    }
    /// The hardware key code of the key.
    var keyCode: Int64 {
        switch self {
        case .fn: 63
        case .custom: -1
        }
    }
}

enum DictationMode: String, Codable, CaseIterable, Identifiable {
    /// Hold to talk, release to insert. A quick tap locks it on, and a second tap ends it.
    case hold
    /// Press once to start, press again to stop.
    case toggle
    var id: String { rawValue }
    var name: String { self == .hold ? "Hold to talk" : "Press to start and stop" }
}

/// Which speech model reads English dictation. Cohere Nano (Core ML) is the default and is downloaded by Nativity. Apple's runs on the
/// Mac with nothing to download (macOS 26 and later) and Parakeet is another open model; both are there to choose, and neither is
/// fetched unless chosen. While Cohere Nano is still downloading, dictation uses Apple's model if the Mac has it.
enum EnglishModelChoice: String, Codable, CaseIterable, Identifiable {
    case cohere, apple, parakeet
    var id: String { rawValue }
    var name: String {
        switch self {
        case .cohere: "Cohere Nano"
        case .apple: "Apple"
        case .parakeet: "Parakeet"
        }
    }
}

/// Which model takes out ums and false starts. The English dictation model (the "writer" pack) is quicker and applies spoken corrections
/// better than Apple's on this Mac, so Automatic uses it whenever it is downloaded and falls back to Apple Intelligence when it is not.
enum CleanupEngine: String, Codable, CaseIterable, Identifiable {
    case automatic, apple, writer
    var id: String { rawValue }
    var name: String {
        switch self {
        case .automatic: "Automatic"
        case .apple: "Apple Intelligence"
        case .writer: "English dictation model"
        }
    }
}

/// A word or phrase the speech model tends to get wrong, and what to write instead.
struct DictionaryEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var heard: String
    var write: String
}

/// One finished dictation, kept on this Mac when history is on.
struct DictationRecord: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date()
    var text: String
    var language: String
    /// The app it was typed into, when known.
    var app: String?
    var seconds: Double
    var words: Int
}

struct DictationSettings: Codable, Equatable {
    /// The master switch. Off means no key is watched at all.
    var enabled = true
    var trigger: DictationTrigger = .fn
    /// The recorded key combination, used when `trigger` is `.custom`.
    var shortcut: CustomShortcut?
    var mode: DictationMode = .hold
    /// Tidy the text before it is typed: spacing, capital letters, spoken "new line", and the personal dictionary.
    var tidy = true
    /// Let the Mac's own language model (Apple Intelligence) take out ums, false starts and self-corrections, when it supports the
    /// language. On by default: it only does anything where it is available, and never changes what was meant.
    var polish = true
    /// Put the clipboard back the way it was after the text has been typed.
    var restoreClipboard = true
    var sounds = true
    var showPill = true
    var keepHistory = true
    var dictionary: [DictionaryEntry] = []
    /// Add a space after the text so the next dictation does not run into it.
    var trailingSpace = true
    /// Press Return after the text. For chat boxes. Off by default.
    var pressReturn = false
    /// Show the words in the pill as they are heard. Off by default: like Granola and Wispr Flow, the text appears all at once
    /// when you finish, already tidied, instead of flickering while you speak.
    var liveText = false
    /// The model that reads English: Cohere Nano, which Nativity downloads by itself. Until it is on the Mac, Apple's model reads
    /// (macOS 26 and later) or Parakeet (older), see `AppSettings.resolvedEnglishEngine`.
    var englishEngine: EnglishModelChoice = .cohere
    /// The model that cleans English dictation: the English dictation model when it is downloaded, otherwise Apple Intelligence.
    var cleanupEngine: CleanupEngine = .automatic
    /// Which microphone to record from: "builtin" (the Mac's own, always, unless the person picks another), "default" (whatever macOS
    /// has chosen), or a device's id.
    var microphone = "builtin"
    /// Lower the Mac's sound to nothing while dictating, and bring it back afterwards.
    var lowerVolume = true

    init() {}

    /// The key's full name, for sentences ("Hold Right Option ⌥").
    var triggerName: String { trigger == .custom ? (shortcut?.label ?? "your shortcut") : trigger.name }
    /// The key's short mark, for key caps and hints.
    var triggerShort: String { trigger == .custom ? (shortcut?.label ?? "⌨") : trigger.short }

    /// Every key is optional on reading, so settings saved by an earlier version still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DictationSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        trigger = try c.decodeIfPresent(DictationTrigger.self, forKey: .trigger) ?? d.trigger
        shortcut = try c.decodeIfPresent(CustomShortcut.self, forKey: .shortcut)
        mode = try c.decodeIfPresent(DictationMode.self, forKey: .mode) ?? d.mode
        tidy = try c.decodeIfPresent(Bool.self, forKey: .tidy) ?? d.tidy
        polish = try c.decodeIfPresent(Bool.self, forKey: .polish) ?? d.polish
        restoreClipboard = try c.decodeIfPresent(Bool.self, forKey: .restoreClipboard) ?? d.restoreClipboard
        sounds = try c.decodeIfPresent(Bool.self, forKey: .sounds) ?? d.sounds
        showPill = try c.decodeIfPresent(Bool.self, forKey: .showPill) ?? d.showPill
        keepHistory = try c.decodeIfPresent(Bool.self, forKey: .keepHistory) ?? d.keepHistory
        dictionary = try c.decodeIfPresent([DictionaryEntry].self, forKey: .dictionary) ?? d.dictionary
        trailingSpace = try c.decodeIfPresent(Bool.self, forKey: .trailingSpace) ?? d.trailingSpace
        pressReturn = try c.decodeIfPresent(Bool.self, forKey: .pressReturn) ?? d.pressReturn
        liveText = try c.decodeIfPresent(Bool.self, forKey: .liveText) ?? d.liveText
        englishEngine = try c.decodeIfPresent(EnglishModelChoice.self, forKey: .englishEngine) ?? d.englishEngine
        cleanupEngine = try c.decodeIfPresent(CleanupEngine.self, forKey: .cleanupEngine) ?? d.cleanupEngine
        microphone = try c.decodeIfPresent(String.self, forKey: .microphone) ?? d.microphone
        lowerVolume = try c.decodeIfPresent(Bool.self, forKey: .lowerVolume) ?? d.lowerVolume
    }
}

struct MeetingSettings: Codable, Equatable {
    /// Offer to take notes when another app starts using the microphone.
    var detectCalls = true
    /// Include what the Mac plays, such as the other people on a call. Off means only the microphone.
    var systemAudio = true
    /// Include the microphone. Off means only what the Mac plays.
    var microphone = true
    var autoSummary = true
    /// Use the title of the calendar event that is on now as the meeting's name.
    var useCalendar = false
    var showPill = true

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MeetingSettings()
        detectCalls = try c.decodeIfPresent(Bool.self, forKey: .detectCalls) ?? d.detectCalls
        systemAudio = try c.decodeIfPresent(Bool.self, forKey: .systemAudio) ?? d.systemAudio
        microphone = try c.decodeIfPresent(Bool.self, forKey: .microphone) ?? d.microphone
        autoSummary = try c.decodeIfPresent(Bool.self, forKey: .autoSummary) ?? d.autoSummary
        useCalendar = try c.decodeIfPresent(Bool.self, forKey: .useCalendar) ?? d.useCalendar
        showPill = try c.decodeIfPresent(Bool.self, forKey: .showPill) ?? d.showPill
    }
}

/// A key plus modifiers that the person recorded as their dictation key.
struct CustomShortcut: Codable, Equatable {
    var keyCode: UInt16
    /// Which of Command, Option, Control and Shift are held, as `NSEvent.ModifierFlags` raw bits.
    var modifiers: UInt
    /// The key as it is shown ("D", "Space", "F13").
    var key: String

    static let command: UInt = 1 << 20
    static let option: UInt = 1 << 19
    static let control: UInt = 1 << 18
    static let shift: UInt = 1 << 17
    static let all: UInt = command | option | control | shift

    /// The four modifiers held, from a keyboard event's flags.
    static func mask(_ flags: CGEventFlags) -> UInt {
        var m: UInt = 0
        if flags.contains(.maskCommand) { m |= command }
        if flags.contains(.maskAlternate) { m |= option }
        if flags.contains(.maskControl) { m |= control }
        if flags.contains(.maskShift) { m |= shift }
        return m
    }

    static func symbols(_ m: UInt) -> String {
        (m & control != 0 ? "⌃" : "") + (m & option != 0 ? "⌥" : "") + (m & shift != 0 ? "⇧" : "") + (m & command != 0 ? "⌘" : "")
    }

    /// "⌃⌥Space"
    var label: String { Self.symbols(modifiers) + key }
}
