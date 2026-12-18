import Foundation

/// Which on-device engine produces the translation.
public enum TranslationEngineChoice: String, CaseIterable, Sendable {
    /// `Translation.framework`.  Offline, needs an installed language pack.
    case appleTranslation
    /// `FoundationModels`.  Needs Apple Intelligence.
    case foundationModels

    /// Unknown persisted values fall back to the system translator, because it
    /// works without Apple Intelligence.
    public static func from(rawValue: String) -> TranslationEngineChoice {
        TranslationEngineChoice(rawValue: rawValue) ?? .appleTranslation
    }

    public var displayName: String {
        switch self {
        case .appleTranslation: return "Apple 系統翻譯"
        case .foundationModels: return "Apple Intelligence (AFM)"
        }
    }

    public var detail: String {
        switch self {
        case .appleTranslation: return "離線翻譯，需要先安裝語言包。"
        case .foundationModels: return "使用裝置上的語言模型，需要 Apple Intelligence。"
        }
    }
}
