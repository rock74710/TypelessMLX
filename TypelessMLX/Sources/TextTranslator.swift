import Foundation
import TypelessCoreAITextSupport

#if canImport(Translation)
import Translation
#endif

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Translates a finished dictation result before it is pasted.
///
/// Every failure path returns the input text unchanged, so a translation
/// problem never costs the user their words.
actor TextTranslator {
    static let shared = TextTranslator()

    static let defaultTimeoutNanoseconds: UInt64 = 15_000_000_000

    /// Used when the recognition language is "auto".  The shipped models
    /// recognize Traditional Chinese.
    static let defaultSourceLanguageCode = "zh-Hant"

    private let validator = TranslationResultValidator()

    init() {}

    /// `AsyncTimeout` reports a thrown error and a timeout the same way, so the
    /// engine result is wrapped to keep the two apart.
    private enum EngineResult: Sendable {
        case text(String)
        case failed(TranslationFailure)
    }

    func translate(
        _ text: String,
        to target: OutputLanguage,
        engine: TranslationEngineChoice,
        sourceLanguageCode: String? = nil,
        timeoutNanoseconds: UInt64 = defaultTimeoutNanoseconds
    ) async -> TranslationOutcome {
        guard target.requiresTranslation, let targetCode = target.localeLanguageCode else {
            return TranslationOutcome(inputText: text, text: text, wasTranslated: false)
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .preservingInput(text, failure: .emptyOutput)
        }

        let source = Self.normalizedSourceCode(sourceLanguageCode)
        // Speaking the target language already produces the wanted output.
        guard Locale.Language(identifier: source).languageCode?.identifier
            != Locale.Language(identifier: targetCode).languageCode?.identifier else {
            return TranslationOutcome(inputText: text, text: text, wasTranslated: false)
        }
        let start = Date()
        let outcome: TranslationOutcome
        switch engine {
        case .appleTranslation:
            outcome = await translateWithSystem(
                text,
                sourceCode: source,
                targetCode: targetCode,
                timeoutNanoseconds: timeoutNanoseconds
            )
        case .foundationModels:
            outcome = await translateWithFoundationModels(
                text,
                target: target,
                timeoutNanoseconds: timeoutNanoseconds
            )
        }

        let ms = Int(Date().timeIntervalSince(start) * 1000)
        if outcome.wasTranslated {
            logInfo("TextTranslator", "\(engine.rawValue) → \(targetCode) in \(ms)ms, \(text.count)→\(outcome.text.count) chars")
        } else {
            logWarn("TextTranslator", "\(engine.rawValue) → \(targetCode) failed in \(ms)ms: \(outcome.failure?.rawValue ?? "unknown")")
        }
        return outcome
    }

    /// Recognition settings store BCP 47 identifiers such as `zh-TW`; the
    /// translator expects a script-qualified Chinese tag.
    static func normalizedSourceCode(_ code: String?) -> String {
        guard let code, !code.isEmpty, code != "auto" else { return defaultSourceLanguageCode }
        switch code {
        case "zh-TW", "zh-HK", "zh-MO": return "zh-Hant"
        case "zh-CN", "zh-SG": return "zh-Hans"
        default: return code
        }
    }

    // MARK: - Apple Translation

    private func translateWithSystem(
        _ text: String,
        sourceCode: String,
        targetCode: String,
        timeoutNanoseconds: UInt64
    ) async -> TranslationOutcome {
        #if canImport(Translation)
        guard #available(macOS 26, *) else {
            return .preservingInput(text, failure: .unavailable)
        }

        let sourceLanguage = Locale.Language(identifier: sourceCode)
        let targetLanguage = Locale.Language(identifier: targetCode)

        switch await LanguageAvailability().status(from: sourceLanguage, to: targetLanguage) {
        case .installed:
            break
        case .supported:
            // The pack can only be downloaded from the system translation UI.
            return .preservingInput(text, failure: .notInstalled)
        case .unsupported:
            return .preservingInput(text, failure: .unavailable)
        @unknown default:
            return .preservingInput(text, failure: .unavailable)
        }

        // A session is built per request: a cached one could still be running a
        // request that timed out, and these types are not documented as safe
        // for concurrent use.
        let session = TranslationSession(installedSource: sourceLanguage, target: targetLanguage)
        let result: EngineResult? = await AsyncTimeout.run(timeoutNanoseconds: timeoutNanoseconds) { [session] in
            do {
                return .text(try await session.translate(text).targetText)
            } catch let error {
                if case TranslationError.notInstalled = error { return .failed(.notInstalled) }
                logWarn("TextTranslator", "System translation failed: \(error.localizedDescription)")
                return .failed(.failed)
            }
        }
        switch result {
        case nil:
            return .preservingInput(text, failure: .timeout)
        case .failed(let failure):
            return .preservingInput(text, failure: failure)
        case .text(let translated):
            return accept(translated, for: text)
        }
        #else
        return .preservingInput(text, failure: .unavailable)
        #endif
    }

    /// Validates engine output and keeps the input when it is not acceptable.
    private func accept(_ candidate: String, for text: String) -> TranslationOutcome {
        let validation = validator.validate(original: text, candidate: candidate)
        guard let accepted = validation.text else {
            return .preservingInput(text, failure: validation.failure ?? .failed)
        }
        return TranslationOutcome(inputText: text, text: accepted, wasTranslated: true)
    }

    // MARK: - Foundation Models

    private func translateWithFoundationModels(
        _ text: String,
        target: OutputLanguage,
        timeoutNanoseconds: UInt64
    ) async -> TranslationOutcome {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else {
            return .preservingInput(text, failure: .unavailable)
        }
        guard case .available = SystemLanguageModel.default.availability else {
            return .preservingInput(text, failure: .unavailable)
        }

        // One session per request keeps the transcript from growing with every
        // dictation, which would slow the model down and eventually overflow it.
        let session = LanguageModelSession()

        let languageName = target == .japanese ? "Japanese" : "English"
        let prompt = """
        Translate the text below into \(languageName).
        Output the translation only. No preface, no notes, no quotation marks, no code block.
        Keep names, numbers and units exact.

        \(text)
        """

        let result: EngineResult? = await AsyncTimeout.run(timeoutNanoseconds: timeoutNanoseconds) { [session] in
            do {
                return .text(try await session.respond(to: prompt).content)
            } catch let error {
                logWarn("TextTranslator", "Foundation Models translation failed: \(error.localizedDescription)")
                return .failed(.failed)
            }
        }
        switch result {
        case nil:
            return .preservingInput(text, failure: .timeout)
        case .failed(let failure):
            return .preservingInput(text, failure: failure)
        case .text(let response):
            return accept(response, for: text)
        }
        #else
        return .preservingInput(text, failure: .unavailable)
        #endif
    }

    // MARK: - Availability for the settings UI

    /// Whether the selected engine can translate into `target` right now.
    nonisolated static func availabilityNote(
        for target: OutputLanguage,
        engine: TranslationEngineChoice
    ) -> String? {
        guard target.requiresTranslation else { return nil }
        switch engine {
        case .appleTranslation:
            #if canImport(Translation)
            if #available(macOS 26, *) { return nil }
            return "系統翻譯需要 macOS 26 或更新版本。"
            #else
            return "此版本未連結系統翻譯框架。"
            #endif
        case .foundationModels:
            #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                if case .available = SystemLanguageModel.default.availability { return nil }
                return "Apple Intelligence 目前不可用，請改用系統翻譯。"
            }
            return "Apple Intelligence 需要 macOS 26 或更新版本。"
            #else
            return "此版本未連結 Apple Intelligence 框架。"
            #endif
        }
    }
}
