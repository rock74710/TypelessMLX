import Foundation

/// Speculate once on a completed pause segment or a repeated sentence prefix.
public struct PreviewPunctuation {
    private var candidate: String?
    public private(set) var started = false
    public init() {}

    public mutating func observe(_ text: String, completedSegment: Bool = false) -> String? {
        guard !started else { return nil }
        if completedSegment, (8...300).contains(text.count) {
            started = true
            return text
        }
        if let candidate, text.hasPrefix(candidate), text.utf8.starts(with: candidate.utf8),
           !text.dropFirst(candidate.count).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            started = true
            return candidate
        }
        candidate = nil
        guard let end = text.lastIndex(where: { "。！？!?".contains($0) }) else { return nil }
        let prefix = String(text[...end])
        if (8...300).contains(prefix.count) { candidate = prefix }
        return nil
    }

    public struct Match {
        public let tail: String
        private let original: String
        private let refined: String

        public init?(_ result: PunctuationRefinementOutcome, final: String) {
            let prefix = result.inputText
            guard result.wasRefined, result.failure == nil, !prefix.isEmpty,
                  final.hasPrefix(prefix), final.utf8.starts(with: prefix.utf8) else { return nil }
            original = final
            refined = result.text
            tail = String(final.dropFirst(prefix.count))
        }

        public func combine(_ suffix: PunctuationRefinementOutcome?) -> PunctuationRefinementOutcome {
            let combined = refined + (suffix?.text ?? (tail.allSatisfy { $0.isWhitespace } ? tail : ""))
            let validation = PunctuationRefinementValidator().validate(original: original, refined: combined)
            let failure = suffix?.failure ?? validation.failure
            let valid = validation.isValid && failure == nil
            return .init(inputText: original, text: valid ? combined : original,
                         wasRefined: valid, failure: valid ? nil : (failure ?? .refinementFailed))
        }
    }
}
