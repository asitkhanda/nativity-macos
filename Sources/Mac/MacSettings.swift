import Foundation

/// The key that is held to dictate. Modifier keys only, because they can be held alone without typing anything.
enum DictationTrigger: String, Codable, CaseIterable, Identifiable {
    case fn, rightOption, rightCommand, rightControl
    var id: String { rawValue }

    var name: String {
        switch self {
        case .fn: "Fn / Globe"
        case .rightOption: "Right Option ⌥"
        case .rightCommand: "Right Command ⌘"
        case .rightControl: "Right Control ⌃"
        }
    }
    var short: String {
        switch self {
        case .fn: "fn"
        case .rightOption: "⌥"
        case .rightCommand: "⌘"
        case .rightControl: "⌃"
        }
    }
    /// The hardware key code of the key.
    var keyCode: Int64 {
        switch self {
        case .fn: 63
        case .rightOption: 61
        case .rightCommand: 54
        case .rightControl: 62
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

/// Which speech model reads English dictation. Apple's runs on the Mac with nothing of ours to download; Parakeet is the open one.
enum EnglishModelChoice: String, Codable, CaseIterable, Identifiable {
    case apple, parakeet
    var id: String { rawValue }
    var name: String { self == .apple ? "Apple" : "Parakeet" }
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
    /// The model that reads English. Parakeet unless the person chooses Apple's.
    var englishEngine: EnglishModelChoice = .parakeet
    /// Which microphone to record from: "builtin" (the Mac's own, always, unless the person picks another), "default" (whatever macOS
    /// has chosen), or a device's id.
    var microphone = "builtin"
    /// Lower the Mac's sound to nothing while dictating, and bring it back afterwards.
    var lowerVolume = true

    init() {}
    /// Every key is optional on reading, so settings saved by an earlier version still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DictationSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        trigger = try c.decodeIfPresent(DictationTrigger.self, forKey: .trigger) ?? d.trigger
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
