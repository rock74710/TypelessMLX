import Foundation
import TypelessCoreAITextSupport

/// App-wide access to the user's snippets.
///
/// This is a thin holder so the settings page and the dictation pipeline read
/// the same store.  All matching and validation rules live in
/// `TypelessCoreAITextSupport`, where an offline test can exercise them.
final class SnippetService {
    static let shared = SnippetService()

    private let store: SnippetStore

    private init() {
        store = SnippetStore(defaults: .standard, storageKey: "userSnippets")
        if store.hasUnreadableData {
            logWarn("SnippetService", "Stored snippets could not be decoded; expansion is off this launch")
        }
    }

    /// True when stored bytes exist but could not be read.  The original bytes
    /// are kept, so the settings page can tell the user instead of replacing
    /// their snippets.
    var hasUnreadableData: Bool { store.hasUnreadableData }

    var snippets: [Snippet] { store.snippets }

    func validate(trigger: String, expansion: String, editingID: UUID? = nil) -> SnippetValidationError? {
        store.validate(trigger: trigger, expansion: expansion, editingID: editingID)
    }

    @discardableResult
    func add(
        trigger: String,
        expansion: String,
        chineseBoundaryConfirmed: Bool = false
    ) -> Result<Snippet, SnippetValidationError> {
        store.add(trigger: trigger, expansion: expansion, chineseBoundaryConfirmed: chineseBoundaryConfirmed)
    }

    func update(_ snippet: Snippet) -> SnippetValidationError? {
        store.update(snippet)
    }

    @discardableResult
    func setEnabled(id: UUID, isEnabled: Bool) -> Bool {
        store.setEnabled(id: id, isEnabled: isEnabled)
    }

    @discardableResult
    func delete(id: UUID) -> Bool {
        store.delete(id: id)
    }

    func apply(_ text: String) -> SnippetApplicationResult {
        store.apply(text)
    }
}
