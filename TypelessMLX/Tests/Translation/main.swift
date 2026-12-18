import Foundation
import TypelessCoreAITextSupport

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError(message)
    }
}

func testOutputLanguageParsing() {
    expect(OutputLanguage.from(rawValue: "source") == .source, "source should parse")
    expect(OutputLanguage.from(rawValue: "japanese") == .japanese, "japanese should parse")
    expect(OutputLanguage.from(rawValue: "english") == .english, "english should parse")

    for invalid in ["", "zh", "JAPANESE", "ja", "日文", "null"] {
        expect(
            OutputLanguage.from(rawValue: invalid) == .source,
            "unknown output language \(invalid) should fall back to source"
        )
    }
}

func testOutputLanguageMetadata() {
    expect(OutputLanguage.source.requiresTranslation == false, "source needs no translation")
    expect(OutputLanguage.japanese.requiresTranslation, "japanese needs translation")
    expect(OutputLanguage.english.requiresTranslation, "english needs translation")

    expect(OutputLanguage.source.localeLanguageCode == nil, "source has no target locale")
    expect(OutputLanguage.japanese.localeLanguageCode == "ja", "japanese maps to ja")
    expect(OutputLanguage.english.localeLanguageCode == "en", "english maps to en")

    expect(OutputLanguage.source.displayName == "原文", "source display name")
    expect(OutputLanguage.japanese.displayName == "日文", "japanese display name")
    expect(OutputLanguage.english.displayName == "英文", "english display name")

    expect(OutputLanguage.source.shortBadge == "原", "source badge")
    expect(OutputLanguage.japanese.shortBadge == "日", "japanese badge")
    expect(OutputLanguage.english.shortBadge == "英", "english badge")

    expect(OutputLanguage.allCases.count == 3, "three output languages")
}

func testTranslationEngineParsing() {
    expect(
        TranslationEngineChoice.from(rawValue: "appleTranslation") == .appleTranslation,
        "apple engine should parse"
    )
    expect(
        TranslationEngineChoice.from(rawValue: "foundationModels") == .foundationModels,
        "AFM engine should parse"
    )
    for invalid in ["", "apple", "afm", "亂碼"] {
        expect(
            TranslationEngineChoice.from(rawValue: invalid) == .appleTranslation,
            "unknown engine \(invalid) should fall back to Apple translation"
        )
    }
    expect(TranslationEngineChoice.allCases.count == 2, "two engines")
}

func testValidatorAcceptsReasonableTranslation() {
    let validator = TranslationResultValidator()
    let result = validator.validate(original: "今天天氣很好", candidate: "The weather is nice today.")
    expect(result.isValid, "a plain translation should pass")
    expect(result.text == "The weather is nice today.", "accepted text should be unchanged")
}

func testValidatorStripsWrappers() {
    let validator = TranslationResultValidator()

    let quoted = validator.validate(original: "你好", candidate: "\"Hello\"")
    expect(quoted.isValid, "surrounding quotes should be stripped, not rejected")
    expect(quoted.text == "Hello", "quotes removed, got \(quoted.text ?? "nil")")

    let fenced = validator.validate(original: "你好", candidate: "```\nHello there\n```")
    expect(fenced.isValid, "code fence should be stripped")
    expect(fenced.text == "Hello there", "fence removed, got \(fenced.text ?? "nil")")

    let padded = validator.validate(original: "你好", candidate: "  Hello  \n")
    expect(padded.isValid, "surrounding whitespace should be trimmed")
    expect(padded.text == "Hello", "whitespace trimmed")
}

func testValidatorRejectsBadOutput() {
    let validator = TranslationResultValidator()

    expect(
        validator.validate(original: "你好", candidate: "").failure == .emptyOutput,
        "empty output should be rejected"
    )
    expect(
        validator.validate(original: "你好", candidate: "   \n ").failure == .emptyOutput,
        "whitespace-only output should be rejected"
    )
    expect(
        validator.validate(
            original: "今天的會議紀錄已經整理好了，請協助確認內容",
            candidate: "今天的會議紀錄已經整理好了，請協助確認內容"
        ).failure == .notTranslated,
        "identical output for a full sentence should be rejected"
    )
    expect(
        validator.validate(original: "你好", candidate: "以下是翻譯結果：Hello").failure == .instructionLeak,
        "prompt leakage should be rejected"
    )
    expect(
        validator.validate(original: "你好", candidate: "Translate the following text: Hello").failure == .instructionLeak,
        "english prompt leakage should be rejected"
    )

    let longSource = String(repeating: "中文句子。", count: 40)
    expect(
        validator.validate(original: longSource, candidate: String(repeating: "word ", count: 400))
            .failure == .lengthOutOfRange,
        "absurdly long output should be rejected"
    )
    expect(
        validator.validate(original: longSource, candidate: "Hi").failure == .lengthOutOfRange,
        "absurdly short output should be rejected"
    )
}

/// A leak marker inside an ordinary sentence is not leakage.  Rejecting it
/// would paste Chinese whenever the user dictates "請幫我翻譯這份檔案".
func testValidatorAllowsMarkerWordsInsideSentences() {
    let validator = TranslationResultValidator()
    let result = validator.validate(
        original: "請幫我翻譯這份檔案",
        candidate: "Please translate the file for me."
    )
    expect(result.isValid, "a sentence containing 'translate the' should pass")
    expect(result.text == "Please translate the file for me.", "text should be unchanged")

    let chinese = validator.validate(original: "會議紀錄如下所述", candidate: "以下是会议记录")
    expect(chinese.failure == .instructionLeak, "a leading 以下是 is still leakage")
}

/// Short utterances expand a lot when translated into English, so the ratio
/// rule must not apply to them.
func testValidatorAllowsShortExpandedTranslations() {
    let validator = TranslationResultValidator()

    let thanks = validator.validate(original: "謝謝", candidate: "Thank you very much.")
    expect(thanks.isValid, "謝謝 → 'Thank you very much.' should pass")

    let ok = validator.validate(original: "好的，沒問題", candidate: "Sure, no problem at all.")
    expect(ok.isValid, "a short polite phrase should pass")

    // A short source must still not license a whole paragraph.
    let runaway = "Okay. " + String(repeating: "Note that this word also means something else. ", count: 6)
    expect(
        validator.validate(original: "好", candidate: runaway).failure == .lengthOutOfRange,
        "a runaway answer to a one-character source should be rejected"
    )
}

/// Kanji-only Chinese often translates to identical Japanese.  The pasted text
/// is the same either way, so a misleading failure notice is worse.
func testValidatorAcceptsIdenticalShortOutput() {
    let validator = TranslationResultValidator()
    let result = validator.validate(original: "東京", candidate: "東京")
    expect(result.isValid, "identical short output should be accepted")
    expect(result.text == "東京", "identical output should be returned as is")

    let longSource = String(repeating: "中文句子。", count: 40)
    expect(
        validator.validate(original: longSource, candidate: longSource).failure == .notTranslated,
        "a long identical answer still means the engine did not translate"
    )
}

func testValidatorKeepsEmptyInputSafe() {
    let validator = TranslationResultValidator()
    expect(
        validator.validate(original: "   ", candidate: "Hello").failure == .emptyOutput,
        "empty source means nothing to translate"
    )
}

testOutputLanguageParsing()
testOutputLanguageMetadata()
testTranslationEngineParsing()
testValidatorAcceptsReasonableTranslation()
testValidatorStripsWrappers()
testValidatorRejectsBadOutput()
testValidatorAllowsMarkerWordsInsideSentences()
testValidatorAllowsShortExpandedTranslations()
testValidatorAcceptsIdenticalShortOutput()
testValidatorKeepsEmptyInputSafe()

print("TranslationTests: all checks passed")
