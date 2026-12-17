import Foundation

/// Extra model packs the Mac downloads. A pack is a folder in Application Support; the feature is usable when its files are there.
/// Packs are published to the mirror (Cloudflare R2, listed in its signed `packs.json`) and `PackStore` downloads them.
///
/// The Mac has two: the English speech model (Cohere Nano) and the English dictation clean-up model. Translation and speaker packs belong to the iOS and Android apps, which have the
/// saved-transcript screens that use them; the Mac is dictation only.
enum FeaturePack: String, CaseIterable, Identifiable {
    /// The on-device English dictation clean-up model for Macs without Apple Intelligence: a Qwen3.5-0.8B fine-tune (Muesli v15, 0.8 GB).
    /// Version 1 of this pack was a Qwen3.5-4B (3 GB); an installed version 1 shows "update available" and is replaced by version 2.
    case writer
    /// The English speech model: Cohere Transcribe 2 Nano, converted to Core ML (Apache-2.0, 0.47 GB installed). It reads English
    /// dictation on the Neural Engine, and is the Mac's default English model.
    case cohere
    /// The other English speech model to choose: NVIDIA's Parakeet TDT 0.6B v2, converted to Core ML (CC BY 4.0, 0.46 GB installed). It
    /// is downloaded only for someone who picks it.
    case parakeet
    var id: String { rawValue }

    /// Whether this pack is one of the English speech models (as opposed to the clean-up model).
    var isEnglishSpeech: Bool { self == .cohere || self == .parakeet }

    var title: String {
        switch self {
        case .cohere: "English speech model"
        case .parakeet: "Parakeet speech model"
        case .writer: "English dictation model"
        }
    }
    /// Size in MB, for the screen's wording.
    var approximateMB: Int {
        switch self {
        case .cohere: 490
        case .parakeet: 465
        case .writer: 820
        }
    }

    var directory: URL {
        AppSupport.base.appendingPathComponent("Packs/\(rawValue)", isDirectory: true)
    }

    /// A file that must exist for the pack to count as installed.
    private var marker: String { "model.safetensors" }

    var isInstalled: Bool {
        if self == .cohere { return CohereNano.isInstalled(in: directory) }
        if self == .parakeet { return ParakeetCoreML.isInstalled(in: directory) }
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(marker).path)
    }

    /// Packs earlier versions of the Mac app downloaded and nothing uses any more (translation and speaker separation, about 600 MB).
    /// They were fetched by the app, not made by the person, so they are removed to give the space back. Safe to run on every launch.
    static func removeRetired() {
        let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        guard let base else { return }
        for name in ["translation", "translation-out", "speakers"] {
            let dir = base.appendingPathComponent("Packs/\(name)", isDirectory: true)
            if FileManager.default.fileExists(atPath: dir.path) { try? FileManager.default.removeItem(at: dir) }
        }
        // The Parakeet model in GGUF form (539 MB), which an earlier Mac app ran with transcribe.cpp. Parakeet is now a Core ML pack.
        let oldParakeet = OfflineModelStore.directory("english-parakeet")
        if FileManager.default.fileExists(atPath: oldParakeet.path) { try? FileManager.default.removeItem(at: oldParakeet) }
    }
}
