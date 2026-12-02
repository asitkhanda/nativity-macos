import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable {
    case sarvam, chariot, elevenlabs, offline
    var id: String { rawValue }
    var name: String {
        switch self {
        case .sarvam: "Sarvam"
        case .chariot: "Chariot"
        case .elevenlabs: "ElevenLabs"
        case .offline: "Offline"
        }
    }
    var letter: String {
        switch self {
        case .sarvam: "S"
        case .chariot: "C"
        case .elevenlabs: "E"
        case .offline: "O"
        }
    }
    /// How many languages the service covers. Offline covers more than the others: SraVaani reads 45 more.
    var count: Int { Languages.for(self).count }
    /// Sarvam, Chariot, and ElevenLabs need an account and a key; Offline runs locally and needs neither.
    var needsKey: Bool { self != .offline }
    var docs: URL {
        switch self {
        case .sarvam: URL(string: "https://docs.sarvam.ai")!
        case .chariot: URL(string: "https://docs.chariot.in")!
        case .elevenlabs: URL(string: "https://elevenlabs.io/docs/api-reference/speech-to-text/convert")!
        case .offline: URL(string: "https://ai4bharat.iitm.ac.in")!
        }
    }
}

struct Lang: Identifiable, Hashable {
    let id: String
    let name: String
    let native: String
    /// Code for Sarvam, or nil when Sarvam does not support the language (only the offline SraVaani model reads it).
    let sarvam: String?
    /// Code for Chariot, or nil when Chariot does not support the language.
    let chariot: String?

    /// ISO 639-1/3 code for ElevenLabs Scribe Realtime, or nil when not supported.
    var elevenlabs: String? {
        switch id {
        case "hi", "bn", "te", "mr", "ta", "ur", "gu", "kn", "or", "ml", "pa", "as", "ne", "sd", "en": id
        default: nil
        }
    }

    func supports(_ p: Provider) -> Bool {
        switch p {
        case .sarvam: sarvam != nil
        case .chariot: chariot != nil
        case .elevenlabs: elevenlabs != nil
        case .offline: true
        }
    }
}

enum Languages {
    // Popular first. Sarvam covers all 22; Chariot covers 11 of them.
    static let all: [Lang] = [
        // English comes first: most dictation on a Mac is in English. Only the offline Parakeet model reads it.
        Lang(id: "en", name: "English", native: "English", sarvam: "en-IN", chariot: nil),
        Lang(id: "hi", name: "Hindi", native: "हिन्दी", sarvam: "hi-IN", chariot: "hi"),
        Lang(id: "bn", name: "Bengali", native: "বাংলা", sarvam: "bn-IN", chariot: "bn"),
        Lang(id: "te", name: "Telugu", native: "తెలుగు", sarvam: "te-IN", chariot: "te"),
        Lang(id: "mr", name: "Marathi", native: "मराठी", sarvam: "mr-IN", chariot: "mr"),
        Lang(id: "ta", name: "Tamil", native: "தமிழ்", sarvam: "ta-IN", chariot: "ta"),
        Lang(id: "ur", name: "Urdu", native: "اردو", sarvam: "ur-IN", chariot: "ur"),
        Lang(id: "gu", name: "Gujarati", native: "ગુજરાતી", sarvam: "gu-IN", chariot: "gu"),
        Lang(id: "kn", name: "Kannada", native: "ಕನ್ನಡ", sarvam: "kn-IN", chariot: "kn"),
        Lang(id: "or", name: "Odia", native: "ଓଡ଼ିଆ", sarvam: "od-IN", chariot: "or"),
        Lang(id: "ml", name: "Malayalam", native: "മലയാളം", sarvam: "ml-IN", chariot: "ml"),
        Lang(id: "pa", name: "Punjabi", native: "ਪੰਜਾਬੀ", sarvam: "pa-IN", chariot: "pa"),
        Lang(id: "as", name: "Assamese", native: "অসমীয়া", sarvam: "as-IN", chariot: nil),
        Lang(id: "mai", name: "Maithili", native: "मैथिली", sarvam: "mai-IN", chariot: nil),
        Lang(id: "ne", name: "Nepali", native: "नेपाली", sarvam: "ne-IN", chariot: nil),
        Lang(id: "sa", name: "Sanskrit", native: "संस्कृतम्", sarvam: "sa-IN", chariot: nil),
        Lang(id: "kok", name: "Konkani", native: "कोंकणी", sarvam: "kok-IN", chariot: nil),
        Lang(id: "doi", name: "Dogri", native: "डोगरी", sarvam: "doi-IN", chariot: nil),
        Lang(id: "brx", name: "Bodo", native: "बड़ो", sarvam: "brx-IN", chariot: nil),
        Lang(id: "sd", name: "Sindhi", native: "سنڌي", sarvam: "sd-IN", chariot: nil),
        Lang(id: "ks", name: "Kashmiri", native: "कॉशुर", sarvam: "ks-IN", chariot: nil),
        Lang(id: "mni", name: "Manipuri", native: "মৈতৈলোন্", sarvam: "mni-IN", chariot: nil),
        Lang(id: "sat", name: "Santali", native: "ᱥᱟᱱᱛᱟᱲᱤ", sarvam: "sat-IN", chariot: nil),
        // Read only by the offline SraVaani model, which covers these 45 more. Languages in this group have no Sarvam or Chariot support.
        Lang(id: "angami", name: "Angami", native: "Angami", sarvam: nil, chariot: nil),
        Lang(id: "angika", name: "Angika", native: "अंगिका", sarvam: nil, chariot: nil),
        Lang(id: "ao", name: "Ao", native: "Ao", sarvam: nil, chariot: nil),
        Lang(id: "awadhi", name: "Awadhi", native: "अवधी", sarvam: nil, chariot: nil),
        Lang(id: "bajjika", name: "Bajjika", native: "बज्जिका", sarvam: nil, chariot: nil),
        Lang(id: "bearybashe", name: "Bearybashe", native: "Beary", sarvam: nil, chariot: nil),
        Lang(id: "bhili", name: "Bhili", native: "भीली", sarvam: nil, chariot: nil),
        Lang(id: "bhojpuri", name: "Bhojpuri", native: "भोजपुरी", sarvam: nil, chariot: nil),
        Lang(id: "bundeli", name: "Bundeli", native: "बुंदेली", sarvam: nil, chariot: nil),
        Lang(id: "chakhesang", name: "Chakhesang", native: "Chakhesang", sarvam: nil, chariot: nil),
        Lang(id: "chakma", name: "Chakma", native: "Chakma", sarvam: nil, chariot: nil),
        Lang(id: "chhattisgarhi", name: "Chhattisgarhi", native: "छत्तीसगढ़ी", sarvam: nil, chariot: nil),
        Lang(id: "en", name: "English", native: "English", sarvam: "en-IN", chariot: nil),
        Lang(id: "garhwali", name: "Garhwali", native: "गढ़वाली", sarvam: nil, chariot: nil),
        Lang(id: "garo", name: "Garo", native: "Garo", sarvam: nil, chariot: nil),
        Lang(id: "gondi", name: "Gondi", native: "गोंडी", sarvam: nil, chariot: nil),
        Lang(id: "halbi", name: "Halbi", native: "हलबी", sarvam: nil, chariot: nil),
        Lang(id: "haryanvi", name: "Haryanvi", native: "हरियाणवी", sarvam: nil, chariot: nil),
        Lang(id: "idu", name: "Idu Mishmi", native: "Idu Mishmi", sarvam: nil, chariot: nil),
        Lang(id: "jaipuri", name: "Jaipuri", native: "जयपुरी", sarvam: nil, chariot: nil),
        Lang(id: "karbi", name: "Karbi", native: "Karbi", sarvam: nil, chariot: nil),
        Lang(id: "khariboli", name: "Khariboli", native: "खड़ीबोली", sarvam: nil, chariot: nil),
        Lang(id: "khortha", name: "Khortha", native: "खोरठा", sarvam: nil, chariot: nil),
        Lang(id: "kokborok", name: "Kokborok", native: "Kokborok", sarvam: nil, chariot: nil),
        Lang(id: "kumaoni", name: "Kumaoni", native: "कुमाऊँनी", sarvam: nil, chariot: nil),
        Lang(id: "kurukh", name: "Kurukh", native: "कुड़ुख़", sarvam: nil, chariot: nil),
        Lang(id: "magadhi", name: "Magadhi", native: "मगही", sarvam: nil, chariot: nil),
        Lang(id: "malvani", name: "Malvani", native: "मालवणी", sarvam: nil, chariot: nil),
        Lang(id: "marwari", name: "Marwari", native: "मारवाड़ी", sarvam: nil, chariot: nil),
        Lang(id: "mizo", name: "Mizo", native: "Mizo", sarvam: nil, chariot: nil),
        Lang(id: "nagamese", name: "Nagamese", native: "Nagamese", sarvam: nil, chariot: nil),
        Lang(id: "nagpuri", name: "Nagpuri", native: "नागपुरी", sarvam: nil, chariot: nil),
        Lang(id: "nyishi", name: "Nyishi", native: "Nyishi", sarvam: nil, chariot: nil),
        Lang(id: "rajasthani", name: "Rajasthani", native: "राजस्थानी", sarvam: nil, chariot: nil),
        Lang(id: "rengma", name: "Rengma", native: "Rengma", sarvam: nil, chariot: nil),
        Lang(id: "rongmei", name: "Rongmei", native: "Rongmei", sarvam: nil, chariot: nil),
        Lang(id: "sadri", name: "Sadri", native: "सादरी", sarvam: nil, chariot: nil),
        Lang(id: "sambalpuri", name: "Sambalpuri", native: "ସମ୍ବଲପୁରୀ", sarvam: nil, chariot: nil),
        Lang(id: "sumi", name: "Sumi", native: "Sumi", sarvam: nil, chariot: nil),
        Lang(id: "surgujia", name: "Surgujia", native: "सरगुजिया", sarvam: nil, chariot: nil),
        Lang(id: "surjapuri", name: "Surjapuri", native: "सुरजापुरी", sarvam: nil, chariot: nil),
        Lang(id: "tagin", name: "Tagin", native: "Tagin", sarvam: nil, chariot: nil),
        Lang(id: "thethi", name: "Thethi", native: "Thethi", sarvam: nil, chariot: nil),
        Lang(id: "tulu", name: "Tulu", native: "ತುಳು", sarvam: nil, chariot: nil),
        Lang(id: "wancho", name: "Wancho", native: "Wancho", sarvam: nil, chariot: nil),
    ]

    /// The 22 languages the online services and the first three offline models know. The rest are SraVaani's.
    static var core: [Lang] { all.filter { $0.sarvam != nil } }

    static func byId(_ id: String) -> Lang { all.first { $0.id == id } ?? all[8] }
    static func `for`(_ p: Provider) -> [Lang] { all.filter { $0.supports(p) } }
    static let coreCount = 22

    /// "Hello" in eight languages, cycled on the welcome screen.
    static let greetings = ["नमस्ते", "নমস্কার", "வணக்கம்", "నమస్కారం", "ನಮಸ್ಕಾರ", "നമസ്കാരം", "નમસ્તે", "ନମସ୍କାର"]

    /// A short greeting per language ("Hello, how are you?"), shown in previews and read aloud in the onboarding try-out.
    static let sample: [String: String] = [
        "en": "Hello, I am typing this with my voice.",
        "or": "ନମସ୍କାର, ଆପଣ କେମିତି ଅଛନ୍ତି?",
        "hi": "नमस्ते, आप कैसे हैं?",
        "bn": "নমস্কার, আপনি কেমন আছেন?",
        "ta": "வணக்கம், நீங்கள் எப்படி இருக்கிறீர்கள்?",
        "te": "నమస్కారం, మీరు ఎలా ఉన్నారు?",
        "mr": "नमस्कार, तुम्ही कसे आहात?",
        "ur": "السلام علیکم، آپ کیسے ہیں؟",
        "gu": "નમસ્તે, તમે કેમ છો?",
        "kn": "ನಮಸ್ಕಾರ, ನೀವು ಹೇಗಿದ್ದೀರಿ?",
        "ml": "നമസ്കാരം, സുഖമാണോ?",
        "pa": "ਸਤ ਸ੍ਰੀ ਅਕਾਲ, ਤੁਸੀਂ ਕਿਵੇਂ ਹੋ?",
        "as": "নমস্কাৰ, আপুনি কেনে আছে?",
        "mai": "प्रणाम, अहाँ कोना छी?",
        "ne": "नमस्ते, तपाईंलाई कस्तो छ?",
        "sa": "नमस्ते, भवान् कथम् अस्ति?",
        "kok": "नमस्कार, तुमी कशे आसात?",
        "doi": "नमस्ते, तुस किय्यां ओ?",
        "sd": "سلام، توهان ڪيئن آهيو؟",
    ]

    /// What to read aloud in the try-out: the sample where there is one, otherwise the language's own name.
    static func tryPhrase(_ l: Lang) -> String { sample[l.id] ?? l.native }
}
