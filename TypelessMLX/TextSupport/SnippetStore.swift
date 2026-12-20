import Foundation

/// One spoken trigger and the text it expands to.
///
/// Snippets are deliberately separate from `VocabularyRule`.  A correction
/// repairs one misrecognized word; a snippet is an intentional shorthand whose
/// expansion may carry newlines, punctuation and URLs that must survive
/// unchanged.
public struct Snippet: Codable, Equatable, Identifiable {
    public let id: UUID
    public var trigger: String
    public var expansion: String
    public var isEnabled: Bool
    public var chineseBoundaryConfirmed: Bool

    public init(
        id: UUID = UUID(),
        trigger: String,
        expansion: String,
        isEnabled: Bool = true,
        chineseBoundaryConfirmed: Bool = false
    ) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
        self.isEnabled = isEnabled
        self.chineseBoundaryConfirmed = chineseBoundaryConfirmed
    }

    private enum CodingKeys: String, CodingKey {
        case id, trigger, expansion, isEnabled, chineseBoundaryConfirmed
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        trigger = try values.decode(String.self, forKey: .trigger)
        expansion = try values.decode(String.self, forKey: .expansion)
        isEnabled = try values.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        chineseBoundaryConfirmed = try values
            .decodeIfPresent(Bool.self, forKey: .chineseBoundaryConfirmed) ?? false
    }
}

/// Why the settings page refused to save a snippet.
public enum SnippetValidationError: String, Error, Equatable, Sendable {
    case emptyTrigger
    case emptyExpansion
    case duplicateTrigger
    case storageUnreadable

    public var message: String {
        switch self {
        case .emptyTrigger: return "請輸入觸發詞"
        case .emptyExpansion: return "請輸入展開文字"
        case .duplicateTrigger: return "觸發詞已存在"
        case .storageUnreadable: return "已儲存的片語無法讀取，請先回報再修改"
        }
    }
}

/// The result of one non-chaining pass over the recognized text.
public struct SnippetApplicationResult: Equatable {
    public let text: String
    /// Snippets that expanded, in the order they matched.  A non-empty list
    /// tells the caller to deliver `text` verbatim.
    public let expandedIDs: [UUID]

    public init(text: String, expandedIDs: [UUID]) {
        self.text = text
        self.expandedIDs = expandedIDs
    }
}

/// Expands spoken triggers into their stored text.
///
/// Two rules apply in order.  A whole utterance that is nothing but a trigger
/// expands even for an unconfirmed Chinese trigger, because the user clearly
/// meant the shorthand.  Otherwise the trigger must match inside the sentence
/// under the same boundary rules as a vocabulary correction.
public struct SnippetExpander {
    /// Sentence-final punctuation the recognizer may add after a lone trigger.
    static let trailingPunctuation = CharacterSet(charactersIn: "。．.，,！!？?、；;：:")

    private let snippets: [Snippet]
    private let corrector: VocabularyCorrector

    public init(snippets: [Snippet]) {
        let usable = snippets.filter {
            $0.isEnabled
                && !$0.trigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !$0.expansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        self.snippets = usable
        // The snippet ID is reused as the rule ID so an applied rule maps back
        // to the snippet that produced it.
        self.corrector = VocabularyCorrector(rules: usable.map {
            VocabularyRule(
                id: $0.id,
                wrong: $0.trigger,
                right: $0.expansion,
                sourceHistoryID: $0.id,
                isEnabled: true,
                chineseBoundaryConfirmed: $0.chineseBoundaryConfirmed
            )
        })
    }

    public func apply(_ text: String) -> SnippetApplicationResult {
        guard !snippets.isEmpty else {
            return SnippetApplicationResult(text: text, expandedIDs: [])
        }
        if let whole = wholeUtteranceMatch(text) {
            return SnippetApplicationResult(text: whole.expansion, expandedIDs: [whole.id])
        }
        let applied = corrector.apply(text)
        return SnippetApplicationResult(text: applied.text, expandedIDs: applied.appliedRuleIDs)
    }

    /// The whole recognized text is one trigger, ignoring surrounding spaces
    /// and the punctuation the recognizer adds at the end.
    private func wholeUtteranceMatch(_ text: String) -> Snippet? {
        let spoken = Self.normalizedUtterance(text)
        guard !spoken.isEmpty else { return nil }
        return snippets.first {
            Self.normalizedUtterance($0.trigger).compare(
                spoken,
                options: [.caseInsensitive],
                range: nil,
                locale: Locale(identifier: "en_US_POSIX")
            ) == .orderedSame
        }
    }

    static func normalizedUtterance(_ text: String) -> String {
        var scalars = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars)
        while let last = scalars.last, trailingPunctuation.contains(last) {
            scalars.removeLast()
        }
        var result = String.UnicodeScalarView()
        result.append(contentsOf: scalars)
        return String(result).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A versioned snippet store backed by `UserDefaults`.
///
/// Unreadable stored data never blocks dictation: the store reports the defect
/// and keeps the original bytes so the user can be told instead of silently
/// losing their snippets.
public final class SnippetStore {
    private struct StoredSnippets: Codable {
        var version: Int
        var snippets: [Snippet]
    }

    public static let currentVersion = 1

    private let defaults: UserDefaults
    private let storageKey: String
    private let lock = NSLock()
    private var stored: StoredSnippets
    private let loadFailed: Bool

    public init(defaults: UserDefaults = .standard, storageKey: String = "userSnippets") {
        self.defaults = defaults
        self.storageKey = storageKey
        let data = defaults.data(forKey: storageKey)
        if let data,
           let decoded = try? JSONDecoder().decode(StoredSnippets.self, from: data),
           decoded.version == Self.currentVersion {
            stored = decoded
            loadFailed = false
        } else {
            stored = StoredSnippets(version: Self.currentVersion, snippets: [])
            // Only call it a defect when bytes exist but cannot be read; an
            // absent key is an ordinary first run.
            loadFailed = data != nil
        }
    }

    /// True when stored bytes exist but could not be decoded.  Expansion stays
    /// off for this launch and the original bytes are left untouched.
    public var hasUnreadableData: Bool { loadFailed }

    public var snippets: [Snippet] {
        lock.lock()
        defer { lock.unlock() }
        return loadFailed ? [] : stored.snippets
    }

    public func validate(trigger: String, expansion: String, editingID: UUID? = nil) -> SnippetValidationError? {
        // Editing on top of bytes that could not be read would silently
        // discard the user's existing snippets, so every change is refused
        // until the stored data is dealt with.
        if loadFailed { return .storageUnreadable }
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTrigger.isEmpty else { return .emptyTrigger }
        guard !expansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .emptyExpansion
        }
        lock.lock()
        defer { lock.unlock() }
        let duplicate = stored.snippets.contains {
            $0.id != editingID
                && $0.trigger.compare(
                    cleanTrigger,
                    options: [.caseInsensitive],
                    range: nil,
                    locale: Locale(identifier: "en_US_POSIX")
                ) == .orderedSame
        }
        return duplicate ? .duplicateTrigger : nil
    }

    @discardableResult
    public func add(
        trigger: String,
        expansion: String,
        chineseBoundaryConfirmed: Bool = false
    ) -> Result<Snippet, SnippetValidationError> {
        if let error = validate(trigger: trigger, expansion: expansion) { return .failure(error) }
        let snippet = Snippet(
            trigger: trigger.trimmingCharacters(in: .whitespacesAndNewlines),
            expansion: expansion,
            chineseBoundaryConfirmed: chineseBoundaryConfirmed
        )
        lock.lock()
        stored.snippets.append(snippet)
        persistLocked()
        lock.unlock()
        return .success(snippet)
    }

    /// Saves an edited snippet.  Returns the reason when nothing was changed.
    public func update(_ snippet: Snippet) -> SnippetValidationError? {
        if let error = validate(
            trigger: snippet.trigger,
            expansion: snippet.expansion,
            editingID: snippet.id
        ) { return error }
        lock.lock()
        defer { lock.unlock() }
        guard let index = stored.snippets.firstIndex(where: { $0.id == snippet.id }) else {
            return nil
        }
        var saved = snippet
        saved.trigger = snippet.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.snippets[index] = saved
        persistLocked()
        return nil
    }

    @discardableResult
    public func setEnabled(id: UUID, isEnabled: Bool) -> Bool {
        guard !loadFailed else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let index = stored.snippets.firstIndex(where: { $0.id == id }) else { return false }
        stored.snippets[index].isEnabled = isEnabled
        persistLocked()
        return true
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        guard !loadFailed else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let index = stored.snippets.firstIndex(where: { $0.id == id }) else { return false }
        stored.snippets.remove(at: index)
        persistLocked()
        return true
    }

    public func apply(_ text: String) -> SnippetApplicationResult {
        SnippetExpander(snippets: snippets).apply(text)
    }

    private func persistLocked() {
        guard !loadFailed else { return }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
