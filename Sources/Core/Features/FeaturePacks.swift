import Foundation

/// Extra model packs that experimental features need. A pack is a folder in Application Support; the feature is usable when
/// its files are there. Publishing and downloading packs (Cloudflare R2) is not built yet, so for now a pack is installed by
/// copying its folder in, which is how the test builds are set up.
enum FeaturePack: String, CaseIterable, Identifiable {
    case translation, translationOut = "translation-out", speakers
    var id: String { rawValue }

    var title: String {
        switch self {
        case .translation: "English translation pack"
        case .translationOut: "Translation into your language pack"
        case .speakers: "Speaker separation pack"
        }
    }
    /// Size in MB, for the screen's wording.
    var approximateMB: Int {
        switch self {
        case .translation: 250
        case .translationOut: 300
        case .speakers: 35
        }
    }

    var directory: URL {
        let base = try! FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return base.appendingPathComponent("Packs/\(rawValue)", isDirectory: true)
    }

    /// A file that must exist for the pack to count as installed.
    private var marker: String { self == .speakers ? "Segmentation.mlmodelc" : "encoder_model.onnx" }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: directory.appendingPathComponent(marker).path) }
}
