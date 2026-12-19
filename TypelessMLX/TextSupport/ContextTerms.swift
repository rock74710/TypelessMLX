import Foundation

/// Why the app did or did not read the text in front of the cursor.
///
/// Every case is a fixed code.  It is safe to log, because it carries no text
/// from the user's document.
public enum ContextReadDecision: String, Equatable, Sendable {
    case allowed
    case featureOff
    case notNativeModel
    case notDictation
    case historyRetry
    case noTarget
    case secureInput
    case secureField
    case unknownApp
    case excludedApp
    case unsupportedRole
}

/// The facts the privacy decision needs, gathered before any text is read.
public struct ContextReadRequest: Equatable, Sendable {
    public let isEnabled: Bool
    public let isNativeSpeechModel: Bool
    public let isDictationRole: Bool
    public let isHistoryRetry: Bool
    public let hasField: Bool
    public let hasSelectionRange: Bool
    public let secureInputActive: Bool
    public let isSecureField: Bool
    public let bundleIdentifier: String?
    public let fieldRole: String?

    public init(
        isEnabled: Bool,
        isNativeSpeechModel: Bool,
        isDictationRole: Bool,
        isHistoryRetry: Bool,
        hasField: Bool,
        hasSelectionRange: Bool,
        secureInputActive: Bool,
        isSecureField: Bool,
        bundleIdentifier: String?,
        fieldRole: String?
    ) {
        self.isEnabled = isEnabled
        self.isNativeSpeechModel = isNativeSpeechModel
        self.isDictationRole = isDictationRole
        self.isHistoryRetry = isHistoryRetry
        self.hasField = hasField
        self.hasSelectionRange = hasSelectionRange
        self.secureInputActive = secureInputActive
        self.isSecureField = isSecureField
        self.bundleIdentifier = bundleIdentifier
        self.fieldRole = fieldRole
    }
}

/// Decides whether the app may read the text in front of the cursor.
///
/// The rules live here, apart from the Accessibility calls, so an offline test
/// can prove that a password field, an excluded application or a disabled
/// switch produces no read at all.
public enum ContextPrivacyPolicy {
    /// Password managers are excluded out of the box.  The user can edit the
    /// list; these identifiers are a starting point, not a complete census.
    public static let defaultExcludedBundleIDs = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.lastpass.LastPass"
    ]

    /// Only an ordinary editable text element is read.
    public static let supportedFieldRoles: Set<String> = ["AXTextField", "AXTextArea"]

    public static func decide(
        _ request: ContextReadRequest,
        excludedBundleIDs: Set<String>
    ) -> ContextReadDecision {
        guard request.isEnabled else { return .featureOff }
        guard request.isNativeSpeechModel else { return .notNativeModel }
        guard request.isDictationRole else { return .notDictation }
        guard !request.isHistoryRetry else { return .historyRetry }
        guard !request.secureInputActive else { return .secureInput }
        guard !request.isSecureField else { return .secureField }
        guard request.hasField, request.hasSelectionRange else { return .noTarget }
        // Without an identifier the exclusion list cannot be checked, so the
        // safe answer is to read nothing.
        guard let bundleIdentifier = request.bundleIdentifier, !bundleIdentifier.isEmpty else {
            return .unknownApp
        }
        guard !excludedBundleIDs.contains(bundleIdentifier) else { return .excludedApp }
        guard let role = request.fieldRole, Self.supportedFieldRoles.contains(role) else {
            return .unsupportedRole
        }
        return .allowed
    }

    /// Parses the newline-separated exclusion list stored in settings.
    public static func excludedBundleIDs(fromStoredList list: String) -> Set<String> {
        Set(
            list.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
    }
}

/// Turns the text in front of the cursor into recognition hint terms.
///
/// `contextualStrings` is a list of words, not a prompt, so the text is never
/// passed through whole.  Only candidate terms leave this type, and only for
/// the current recognition request.
///
/// Segmentation uses `CFStringTokenizer`, not `NLTokenizer`.  On this project
/// `NLTokenizer` silently skipped whole stretches of Traditional Chinese, and
/// `NLTagger`'s name scheme returned nothing for Chinese personal names, so
/// neither could support the acceptance criteria.  A Chinese name arrives as
/// single characters even from a working segmenter, so a run of single Han
/// characters is rejoined into one candidate.
public enum ContextTermExtractor {
    /// The most text ever read in front of the cursor.
    public static let maxContextCharacters = 600

    /// The most candidate terms returned before the recognizer's own cap.
    public static let maxCandidateTerms = 50

    /// Longest run of single Han characters treated as one name.
    static let maxJoinedNameLength = 4

    public static func extract(from text: String, maxTerms: Int = maxCandidateTerms) -> [String] {
        guard maxTerms > 0 else { return [] }
        let source = String(text.suffix(maxContextCharacters))
        guard !source.isEmpty else { return [] }

        // Each candidate keeps where it ended, so terms nearest the cursor can
        // be offered to the recognizer first.
        var candidates: [(term: String, end: Int, length: Int)] = []
        func collect(_ term: String, end: Int) {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { return }
            candidates.append((trimmed, end, trimmed.count))
        }

        // A run of single Han characters usually ends with a personal name,
        // because the segmenter splits names but keeps ordinary words whole.
        // Only the two-to-four character endings of each run are offered: all
        // inner windows would bury the real names in fragments.
        var pendingSingles: [(text: String, end: Int)] = []
        func flushSingles() {
            defer { pendingSingles.removeAll() }
            guard pendingSingles.count >= 2 else { return }
            let end = pendingSingles.last!.end
            for length in 2...min(maxJoinedNameLength, pendingSingles.count) {
                collect(pendingSingles.suffix(length).map(\.text).joined(), end: end)
            }
        }

        for token in Self.segment(source) {
            let text = token.text
            if Self.isAllHan(text) {
                if text.count == 1 {
                    pendingSingles.append((text, token.end))
                    continue
                }
                flushSingles()
                if (2...6).contains(text.count) { collect(text, end: token.end) }
                continue
            }
            flushSingles()
            // Latin words and identifiers, including all-lowercase ones.
            if Self.isLatinWord(text) { collect(text, end: token.end) }
        }
        flushSingles()

        // Nearest the cursor first; at the same end position the longer term
        // wins.  Duplicates keep the spelling closest to the cursor.
        let ordered = candidates.sorted {
            $0.end == $1.end ? $0.length > $1.length : $0.end > $1.end
        }
        var seen = Set<String>()
        var result: [String] = []
        for candidate in ordered {
            let key = candidate.term.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(candidate.term)
            if result.count == maxTerms { break }
        }
        return result
    }

    struct Token {
        let text: String
        /// Offset of the token's end, in UTF-16 units from the start.
        let end: Int
    }

    static func segment(_ source: String) -> [Token] {
        let ns = source as NSString
        guard ns.length > 0 else { return [] }
        let tokenizer = CFStringTokenizerCreate(
            nil,
            source as CFString,
            CFRangeMake(0, ns.length),
            kCFStringTokenizerUnitWordBoundary,
            Locale(identifier: "zh_TW") as CFLocale
        )
        var tokens: [Token] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard range.location >= 0, range.length > 0,
                  range.location + range.length <= ns.length else { continue }
            let text = ns.substring(with: NSRange(location: range.location, length: range.length))
            tokens.append(Token(text: text, end: range.location + range.length))
        }
        return tokens
    }

    /// A complete Latin word or identifier: a letter followed by letters,
    /// digits, underscores or hyphens.
    static func isLatinWord(_ text: String) -> Bool {
        guard let first = text.first, Self.isLatinLetter(first), text.count >= 2 else { return false }
        return text.dropFirst().allSatisfy(Self.isWordContinuation)
    }

    private static func isLatinLetter(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else {
            return false
        }
        return (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
    }

    private static func isWordContinuation(_ character: Character) -> Bool {
        if isLatinLetter(character) { return true }
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else {
            return false
        }
        return (scalar.value >= 48 && scalar.value <= 57) || scalar.value == 95 || scalar.value == 45
    }

    static func isAllHan(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return text.unicodeScalars.allSatisfy { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0xF900...0xFAFF).contains(scalar.value)
        }
    }
}
