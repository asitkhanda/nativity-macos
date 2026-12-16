import Foundation

/// The offline options, described to people by what they feel rather than by model names.
enum OfflineTier: String, Codable, CaseIterable, Identifiable {
    /// A tiny model for one language (about 30 MB) that also keeps English words in English letters. The fastest and lightest,
    /// and the default.
    case lite
    /// A small model for one language (about 140 MB). Starts fast and is light on memory and battery.
    case quick
    /// The large multilingual model (about 680 MB). More accurate, slower and heavier.
    case accurate
    /// One model for 65 languages and dialects (about 500 MB), including 45 the others cannot read. No language is picked: it
    /// works out what is being said.
    case vaani
    /// English only: NVIDIA's Parakeet TDT 0.6B v2, run by the Handy project's open transcribe.cpp engine. It is not one of the
    /// Indian-language models and is picked by the language, never from the model list.
    case english

    var id: String { rawValue }

    // The raw values above are what is saved on the phone, so they stay. What people see is the model's own name, which
    // is what lets more models be added later without a scheme of "Lite, Quick, Accurate" running out. How a model compares
    // with the others is not part of its name: see `ModelAdvice.badge`, which works that out for each language.
    var title: String {
        switch self {
        case .lite: "Shruti"
        case .quick: "IndicConformer"
        case .accurate: "IndicConformer XL"
        case .vaani: "SraVaani"
        case .english: "Parakeet"
        }
    }
    /// Who made the model.
    var maker: String {
        switch self {
        case .lite: "Udgam Labs"
        case .quick, .accurate: "AI4Bharat"
        case .vaani: "ARTPARK-IISc"
        case .english: "NVIDIA, run with transcribe.cpp"
        }
    }
}

struct OfflineFile: Codable, Hashable {
    let name: String
    let url: URL
    let size: Int64
    let sha256: String
}

/// Everything that has to be on the phone for one offline model to work.
struct OfflinePackage: Identifiable, Hashable {
    let tier: OfflineTier
    /// Quick packages are per language; the Accurate package serves all of them.
    let language: String?
    let files: [OfflineFile]

    var id: String {
        switch tier {
        case .accurate: "accurate"
        case .vaani: "sravaani"
        case .english: "english-parakeet"
        case .quick: "quick-\(language ?? "")"
        case .lite: "lite-\(language ?? "")"
        }
    }
    var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }
}

/// The pinned list of model files (exact commits and SHA-256 checksums), bundled with the app so downloads can be verified.
struct OfflineCatalog: Decodable {
    struct Group: Decodable {
        let repo: String
        let commit: String
        let files: [OfflineFile]
    }

    let accurate: Group
    let quick: [String: Group]
    /// SraVaani: one group of files for every language it reads.
    var vaani: Group? = nil
    /// One tiny Shruti model per language, for every language.
    var lite: [String: Group]? = nil
    /// The English dictation model (one GGUF file).
    var english: Group? = nil
    /// Extra servers that hold the same files, each named by its SHA-256 (`<base>/<sha256>`). They are tried alongside the
    /// original address, and the fastest wins. Adding a closer server here needs no other change.
    var mirrors: [URL]? = nil

    var mirrorBases: [URL] { mirrors ?? [] }

    static let shared: OfflineCatalog = {
        guard let url = Bundle.main.url(forResource: "OfflineCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(OfflineCatalog.self, from: data) else {
            return OfflineCatalog(accurate: Group(repo: "", commit: "", files: []), quick: [:])
        }
        return catalog
    }()

    func hasLite(_ language: String) -> Bool { lite?[language] != nil }

    /// Quick models exist for every language except Assamese, which only the Accurate model covers.
    func hasQuick(_ language: String) -> Bool { quick[language] != nil }

    /// The 22 languages the first three models know; SraVaani reads these except Urdu and Kashmiri, and 45 more.
    func hasAccurate(_ language: String) -> Bool { Languages.all.first { $0.id == language }?.sarvam != nil }
    func hasVaani(_ language: String) -> Bool { vaani != nil && !Self.notInVaani.contains(language) }
    /// English has its own model and none of the others read it.
    func hasEnglish(_ language: String) -> Bool { language == "en" && english != nil }
    static let notInVaani: Set<String> = ["ur", "ks"]

    func supports(_ tier: OfflineTier, language: String) -> Bool {
        switch tier {
        case .lite: hasLite(language)
        case .quick: hasQuick(language)
        case .accurate: hasAccurate(language)
        case .vaani: hasVaani(language)
        case .english: hasEnglish(language)
        }
    }

    /// The tier that will really be used: the one asked for where it reads the language, otherwise the next best that does
    /// (Lite, then Quick, then Accurate, then SraVaani, which is the only one for languages outside the first 22).
    func effectiveTier(_ wanted: OfflineTier, language: String) -> OfflineTier {
        if language == "en" { return .english }
        var order: [OfflineTier]
        switch wanted {
        case .lite: order = [.lite, .quick, .accurate, .vaani]
        case .quick: order = [.quick, .accurate, .vaani]
        case .accurate: order = [.accurate, .vaani]
        case .vaani: order = [.vaani, .accurate, .quick, .lite]
        case .english: order = [.lite, .quick, .accurate, .vaani]
        }
        return order.first { supports($0, language: language) } ?? .accurate
    }

    func package(_ tier: OfflineTier, language: String) -> OfflinePackage? {
        switch effectiveTier(tier, language: language) {
        case .accurate: return accurate.files.isEmpty ? nil : OfflinePackage(tier: .accurate, language: nil, files: accurate.files)
        case .vaani: return vaani.map { OfflinePackage(tier: .vaani, language: nil, files: $0.files) }
        case .english: return english.map { OfflinePackage(tier: .english, language: "en", files: $0.files) }
        case .lite: return lite?[language].map { OfflinePackage(tier: .lite, language: language, files: $0.files) }
        case .quick: return quick[language].map { OfflinePackage(tier: .quick, language: language, files: $0.files) }
        }
    }
}

extension OfflineCatalog {
    /// Every model in the catalog, the smallest first: Shruti for each language, then the two multilingual models, then
    /// IndicConformer for each language.
    var everyPackage: [OfflinePackage] {
        var out: [OfflinePackage] = []
        // English first: most dictation on a Mac is in English, so its model is the first one fetched.
        if let english { out.append(OfflinePackage(tier: .english, language: "en", files: english.files)) }
        for (language, group) in (lite ?? [:]).sorted(by: { $0.key < $1.key }) { out.append(OfflinePackage(tier: .lite, language: language, files: group.files)) }
        if !accurate.files.isEmpty { out.append(OfflinePackage(tier: .accurate, language: nil, files: accurate.files)) }
        if let vaani { out.append(OfflinePackage(tier: .vaani, language: nil, files: vaani.files)) }
        for (language, group) in quick.sorted(by: { $0.key < $1.key }) { out.append(OfflinePackage(tier: .quick, language: language, files: group.files)) }
        return out
    }
}

extension OfflineTier {
    /// Which tier to suggest. Lite is the default for everyone: it is about 30 MB, starts at once, and keeps English words in
    /// English letters. Quick and Accurate stay available, and are suggested per language where they read more precisely.
    /// On a Mac, IndicConformer (about 140 MB for the language in use): far more accurate than Shruti, and the model Nativity fetches
    /// for everyone. Shruti, IndicConformer XL and SraVaani are not downloaded unless the person picks them, or accepts the advice
    /// shown when they switch to a language one of them reads more precisely (`ModelAdvice.suggestion`).
    static var recommended: OfflineTier {
        #if os(macOS)
        .quick
        #else
        .lite
        #endif
    }
}

enum ByteFormat {
    static func megabytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_000_000
        return mb >= 1000 ? String(format: "%.1f GB", mb / 1000) : String(format: "%.0f MB", mb)
    }
}
