import Foundation

/// The language the dictation result is pasted in.
///
/// `source` keeps the speech-recognition output untouched.  The other cases
/// require a translation step before the text reaches the pasteboard.
public enum OutputLanguage: String, CaseIterable, Sendable {
    case source
    case japanese
    case english

    /// Persisted values come from `AppStorage`, so unknown strings must not
    /// silently change behavior.  Anything unrecognized keeps the original
    /// text, which is the only always-safe output.
    public static func from(rawValue: String) -> OutputLanguage {
        OutputLanguage(rawValue: rawValue) ?? .source
    }

    public var requiresTranslation: Bool {
        self != .source
    }

    /// BCP 47 primary language code used to build a translation target.
    public var localeLanguageCode: String? {
        switch self {
        case .source: return nil
        case .japanese: return "ja"
        case .english: return "en"
        }
    }

    public var displayName: String {
        switch self {
        case .source: return "原文"
        case .japanese: return "日文"
        case .english: return "英文"
        }
    }

    /// One character shown in the recording indicator.
    public var shortBadge: String {
        switch self {
        case .source: return "原"
        case .japanese: return "日"
        case .english: return "英"
        }
    }
}
