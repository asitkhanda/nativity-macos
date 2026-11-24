import Foundation

/// Extra model packs that experimental features need. A pack is a folder in Application Support; the feature is usable when
/// its files are there. Packs are published to the mirror (Cloudflare R2, listed in its `packs.json`) and `PackStore` downloads
/// them; on the Mac they are fetched automatically when an Experimental feature is switched on.
enum FeaturePack: String, CaseIterable, Identifiable {
    case translation, translationOut = "translation-out", speakers
    /// The on-device English writing model (Qwen3.5-4B) for dictation clean-up and meeting notes on Macs without Apple Intelligence.
    case writer
    /// A smaller one (Qwen3.5-2B) for phones.
    case writerLite = "writer-lite"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .translation: "English translation pack"
        case .translationOut: "Translation into your language pack"
        case .speakers: "Speaker separation pack"
        case .writer: "English notes model"
        case .writerLite: "English notes model (light)"
        }
    }
    /// Size in MB, for the screen's wording.
    var approximateMB: Int {
        switch self {
        case .translation: 250
        case .translationOut: 300
        case .speakers: 35
        case .writer: 3100
        case .writerLite: 1750
        }
    }

    var directory: URL {
        let base = try! FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return base.appendingPathComponent("Packs/\(rawValue)", isDirectory: true)
    }

    /// A file that must exist for the pack to count as installed.
    private var marker: String {
        switch self {
        case .speakers: "Segmentation.mlmodelc"
        case .writer, .writerLite: "model.safetensors"
        default: "encoder_model.onnx"
        }
    }

    /// The packs a Mac fetches when Experimental is on (the light writing model is for phones).
    static var forMac: [FeaturePack] { allCases.filter { $0 != .writerLite } }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: directory.appendingPathComponent(marker).path) }
}
