import Foundation

/// Why a translation did not reach the pasteboard.
public enum TranslationFailure: String, Sendable {
    /// No engine available on this machine.
    case unavailable
    /// The system translator has no language pack for this pair.
    case notInstalled
    /// The engine did not answer in time.
    case timeout
    /// Empty source text or empty engine output.
    case emptyOutput
    /// The engine returned the source text unchanged.
    case notTranslated
    /// The output still contains prompt text or a code fence.
    case instructionLeak
    /// The output is far too short or too long to be a translation.
    case lengthOutOfRange
    /// Any other engine error.
    case failed
}

/// The result of one translation attempt.
public struct TranslationOutcome: Sendable {
    public let inputText: String
    public let text: String
    public let wasTranslated: Bool
    public let failure: TranslationFailure?

    public init(inputText: String, text: String, wasTranslated: Bool, failure: TranslationFailure? = nil) {
        self.inputText = inputText
        self.text = text
        self.wasTranslated = wasTranslated
        self.failure = failure
    }

    /// Keeps the original text, so a failure never drops the user's words.
    public static func preservingInput(_ text: String, failure: TranslationFailure) -> TranslationOutcome {
        TranslationOutcome(inputText: text, text: text, wasTranslated: false, failure: failure)
    }

    /// A short notice shown in the indicator and the history entry.
    public var failureNote: String? {
        switch failure {
        case nil: return nil
        case .unavailable: return "翻譯引擎不可用，已貼上原文。"
        case .notInstalled: return "尚未安裝語言包，已貼上原文。"
        case .timeout: return "翻譯逾時，已貼上原文。"
        case .emptyOutput, .notTranslated, .instructionLeak, .lengthOutOfRange, .failed:
            return "翻譯未通過檢查，已貼上原文。"
        }
    }
}

/// Checks engine output before it replaces the recognized text.
///
/// A language model can answer with a preamble, a code fence or the prompt
/// itself.  Pasting that into the user's document is worse than pasting the
/// original text, so every suspicious result is rejected.
public struct TranslationResultValidator {
    /// Accepted output length relative to the source length.
    public static let minimumLengthRatio = 0.2
    public static let maximumLengthRatio = 6.0

    /// Short utterances expand far more than long ones, so the ratio rule only
    /// applies once there is enough text for it to mean anything.
    public static let minimumSourceLengthForRatio = 12

    /// Largest accepted output for a source below that length.
    public static let shortSourceOutputLimit = 80

    /// Markers that indicate a preamble.  They are only rejected at the start
    /// of the output: the same words appear inside ordinary sentences.
    private static let leadingLeakMarkers = [
        "以下是",
        "translate the",
        "translation:",
        "原文：",
        "譯文："
    ]

    public struct Validation: Sendable {
        public let text: String?
        public let failure: TranslationFailure?

        public var isValid: Bool { failure == nil }
    }

    public init() {}

    public func validate(original: String, candidate: String) -> Validation {
        let source = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            return Validation(text: nil, failure: .emptyOutput)
        }

        let cleaned = Self.stripWrappers(candidate)
        guard !cleaned.isEmpty else {
            return Validation(text: nil, failure: .emptyOutput)
        }

        let lowercased = cleaned.lowercased()
        if lowercased.contains("```") {
            return Validation(text: nil, failure: .instructionLeak)
        }
        for marker in Self.leadingLeakMarkers where lowercased.hasPrefix(marker) {
            return Validation(text: nil, failure: .instructionLeak)
        }

        // Kanji-only Chinese can translate to identical Japanese, so short
        // identical output is accepted; the pasted text is the same either way.
        if cleaned == source {
            guard source.count < Self.minimumSourceLengthForRatio else {
                return Validation(text: nil, failure: .notTranslated)
            }
            return Validation(text: cleaned, failure: nil)
        }

        // A short source still cannot justify a paragraph: the ratio rule does
        // not apply, so an absolute ceiling takes its place.
        guard source.count >= Self.minimumSourceLengthForRatio else {
            guard cleaned.count <= Self.shortSourceOutputLimit else {
                return Validation(text: nil, failure: .lengthOutOfRange)
            }
            return Validation(text: cleaned, failure: nil)
        }

        let ratio = Double(cleaned.count) / Double(source.count)
        guard ratio >= Self.minimumLengthRatio, ratio <= Self.maximumLengthRatio else {
            return Validation(text: nil, failure: .lengthOutOfRange)
        }

        return Validation(text: cleaned, failure: nil)
    }

    /// Removes a surrounding code fence and one layer of matching quotes.
    static func stripWrappers(_ text: String) -> String {
        var lines = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)

        if let first = lines.first, first.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
            lines.removeFirst()
            if let last = lines.last, last.trimmingCharacters(in: .whitespaces) == "```" {
                lines.removeLast()
            }
        }

        var result = lines
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let pairs: [(Character, Character)] = [
            ("\"", "\""), ("'", "'"), ("「", "」"), ("『", "』"), ("“", "”"), ("‘", "’")
        ]
        for (open, close) in pairs where result.count >= 2 {
            if result.first == open, result.last == close {
                result = String(result.dropFirst().dropLast())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        return result
    }
}
