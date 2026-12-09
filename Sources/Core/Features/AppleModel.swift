import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Whether the Mac's own language model (Apple Intelligence) can be used, for dictation clean-up. When it cannot, the English dictation
/// model from the mirror does the job instead.
enum AppleModel {
    /// Whether the language model can be used right now, and why not when it cannot.
    static var status: (available: Bool, reason: String?) {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return (true, nil)
            case .unavailable(let why):
                switch why {
                case .deviceNotEligible: return (false, "This Mac does not support Apple Intelligence.")
                case .appleIntelligenceNotEnabled: return (false, "Apple Intelligence is switched off in \(Platform.settingsPhrase).")
                case .modelNotReady: return (false, "Apple's language model is still getting ready on this \(Platform.device).")
                @unknown default: return (false, "Apple's language model is not available.")
                }
            }
        }
        #endif
        return (false, "Needs Apple Intelligence.")
    }

    /// Whether Apple's model reads this language.
    static func supports(languageCode: String) -> Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return SystemLanguageModel.default.supportsLocale(Locale(identifier: languageCode)) }
        #endif
        return false
    }
}
