import Foundation

/// Why a voice-command rewrite was not pasted.
///
/// Unlike translation, a failed rewrite pastes nothing at all: the user's
/// selected text is still in their document, and replacing it with a bad
/// rewrite would destroy work that cannot be recovered from the clipboard.
public enum CommandRewriteFailure: String, Error, Equatable, Sendable {
    case unavailable
    case timeout
    case emptyInstruction
    case emptyOutput
    case unchanged
    case instructionLeak
    case lengthOutOfRange
    case lostNumberOrURL
    case failed

    /// A short notice shown in the indicator and the history entry.  Every
    /// message ends by saying the document was left alone.
    public var note: String {
        switch self {
        case .unavailable: return "Apple Intelligence 不可用，選取文字未變更。"
        case .timeout: return "改寫逾時，選取文字未變更。"
        case .emptyInstruction: return "未辨識到指令，選取文字未變更。"
        default: return "改寫未通過檢查，選取文字未變更。"
        }
    }
}

/// Checks a rewrite before it may replace the user's selection.
public struct CommandResultValidator {
    /// Longest accepted selection.  A longer one is refused before recording,
    /// so a timeout cannot leave a half-rewritten document.
    public static let maxSelectionLength = 4000

    /// A rewrite may not grow past three times the original.
    public static let maximumLengthRatio = 3.0

    /// Below this ratio the output is only accepted for a summary request.
    public static let minimumLengthRatio = 0.1

    /// Short selections expand freely, so the lower bound needs enough text.
    public static let minimumSourceLengthForRatio = 12

    /// A very short selection may still grow past three times its length, but
    /// never past this many characters.
    public static let shortSourceOutputLimit = 80

    /// Markers that indicate a preamble, matched at the start only.
    static let leadingLeakMarkers = [
        "以下是",
        "這是改寫",
        "改寫後",
        "改寫結果",
        "here is",
        "here's",
        "rewritten text",
        "instruction:",
        "text:"
    ]

    /// Instructions that legitimately ask for a much shorter result.
    static let shorteningMarkers = [
        "摘要", "總結", "重點", "一句話", "summary", "summarize", "tl;dr"
    ]

    public init() {}

    public func validate(
        original: String,
        instruction: String,
        candidate: String
    ) -> Result<String, CommandRewriteFailure> {
        let source = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return .failure(.emptyOutput) }
        guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.emptyInstruction)
        }

        // A code fence means the model answered with a block, not a rewrite.
        // It is refused outright rather than unwrapped: unwrapping would hide
        // the defect and can also strip quotation marks the user selected.
        if candidate.contains("```") { return .failure(.instructionLeak) }

        let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return .failure(.emptyOutput) }

        let lowercased = cleaned.lowercased()
        for marker in Self.leadingLeakMarkers where lowercased.hasPrefix(marker) {
            return .failure(.instructionLeak)
        }
        guard cleaned != source else { return .failure(.unchanged) }

        // The upper bound applies to every selection.  A short selection with
        // a long answer is exactly the case that would bury the user's text.
        let ratio = Double(cleaned.count) / Double(source.count)
        guard ratio <= Self.maximumLengthRatio
            || cleaned.count <= Self.shortSourceOutputLimit else {
            return .failure(.lengthOutOfRange)
        }
        if source.count >= Self.minimumSourceLengthForRatio,
           ratio < Self.minimumLengthRatio,
           !Self.asksForShortening(instruction) {
            return .failure(.lengthOutOfRange)
        }

        guard Self.preservesNumbersAndURLs(source: source, candidate: cleaned) else {
            return .failure(.lostNumberOrURL)
        }
        return .success(cleaned)
    }

    static func asksForShortening(_ instruction: String) -> Bool {
        let lowercased = instruction.lowercased()
        return shorteningMarkers.contains { lowercased.contains($0) }
    }

    /// Every number and web address in the selection must survive the rewrite,
    /// at least as often as it appeared.
    static func preservesNumbersAndURLs(source: String, candidate: String) -> Bool {
        let sourceDigits = digitRuns(in: normalizedDigits(source))
        let candidateDigits = digitRuns(in: normalizedDigits(candidate))
        for (run, count) in sourceDigits where candidateDigits[run, default: 0] < count {
            return false
        }
        for url in webAddresses(in: source) where !candidate.contains(url) {
            return false
        }
        return true
    }

    /// Full-width digits are compared as ASCII so a reformatted number still
    /// counts as preserved.
    static func normalizedDigits(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0xFF10...0xFF19).contains(scalar.value)
                ? Unicode.Scalar(scalar.value - 0xFF10 + 48)!
                : scalar
        }))
    }

    static func digitRuns(in text: String) -> [String: Int] {
        var runs: [String: Int] = [:]
        var current = ""
        for character in text {
            if character.isNumber, character.isASCII {
                current.append(character)
            } else if !current.isEmpty {
                runs[current, default: 0] += 1
                current = ""
            }
        }
        if !current.isEmpty { runs[current, default: 0] += 1 }
        return runs
    }

    static func webAddresses(in text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let ns = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }
}
