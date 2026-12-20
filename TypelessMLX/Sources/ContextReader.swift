import Cocoa
import TypelessCoreAITextSupport

/// Reads a short piece of the focused field and turns it into recognition
/// hint terms.
///
/// Nothing is stored.  The text in front of the cursor exists only inside
/// `collectTerms`; the caller receives candidate terms and nothing else.  The
/// read happens on a background queue so recording never waits for it.
enum ContextReader {
    /// Decides first, then reads.  `completion` always runs on the main queue
    /// and receives an empty list whenever reading is not allowed or fails.
    static func collectTerms(
        target: PasteTarget?,
        isEnabled: Bool,
        isNativeSpeechModel: Bool,
        isDictationRole: Bool,
        isHistoryRetry: Bool,
        excludedBundleIDs: Set<String>,
        completion: @escaping ([String]) -> Void
    ) {
        // The settings, model and role are checked before any Accessibility
        // call: those calls run on the main thread and a stuck application
        // would otherwise delay the start of recording.
        guard isEnabled, isNativeSpeechModel, isDictationRole, !isHistoryRetry else {
            completion([])
            return
        }
        let request = ContextReadRequest(
            isEnabled: isEnabled,
            isNativeSpeechModel: isNativeSpeechModel,
            isDictationRole: isDictationRole,
            isHistoryRetry: isHistoryRetry,
            hasField: target?.field != nil,
            hasSelectionRange: target?.selection != nil,
            secureInputActive: TextPaster.secureInputActive,
            isSecureField: target.map(TextPaster.fieldLooksSecure) ?? true,
            bundleIdentifier: target?.bundleIdentifier,
            fieldRole: target.flatMap(TextPaster.fieldRole)
        )
        let decision = ContextPrivacyPolicy.decide(request, excludedBundleIDs: excludedBundleIDs)
        guard decision == .allowed, let target else {
            // A refusal before any Accessibility call is the common case; it
            // is not worth a log line of its own.
            if decision != .featureOff {
                logInfo("ContextReader", "Context decision=\(decision.rawValue) terms=0")
            }
            completion([])
            return
        }
        let start = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            var terms: [String] = []
            var readFailed = false
            // The field text is a local value here and nowhere else.  It goes
            // out of scope with this block.
            if let text = TextPaster.textBeforeCursor(
                in: target,
                limit: ContextTermExtractor.maxContextCharacters
            ) {
                terms = ContextTermExtractor.extract(from: text)
            } else {
                readFailed = true
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let code = readFailed ? ContextReadDecision.noTarget.rawValue : decision.rawValue
            logInfo("ContextReader", "Context decision=\(code) terms=\(terms.count) ms=\(ms)")
            DispatchQueue.main.async { completion(terms) }
        }
    }
}
