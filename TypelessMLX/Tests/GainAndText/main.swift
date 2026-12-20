import Foundation
import AVFoundation
import TypelessCoreAIAudioTapSupport
import TypelessCoreAITextSupport

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError(message)
    }
}

func close(_ actual: Float, _ expected: Float, tolerance: Float = 0.0001) -> Bool {
    abs(actual - expected) <= tolerance
}

func floatBuffer(channels: AVAudioChannelCount, interleaved: Bool = false, frames: AVAudioFrameCount = 8) throws -> AVAudioPCMBuffer {
    guard let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 48_000,
        channels: channels,
        interleaved: interleaved
    ), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
        throw NSError(domain: "TypelessCoreAIGainAndTextTests", code: 1)
    }
    buffer.frameLength = frames
    return buffer
}

func samples(_ buffer: AVAudioPCMBuffer) -> [Float] {
    let list = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
    return list.flatMap { audioBuffer in
        let pointer = audioBuffer.mData!.assumingMemoryBound(to: Float.self)
        let count = Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
        return Array(UnsafeBufferPointer(start: pointer, count: count))
    }
}

func setSamples(_ values: [Float], in buffer: AVAudioPCMBuffer) {
    let list = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
    var valueIndex = 0
    for audioBuffer in list {
        let pointer = audioBuffer.mData!.assumingMemoryBound(to: Float.self)
        let count = Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
        for sampleIndex in 0..<count {
            pointer[sampleIndex] = values[valueIndex]
            valueIndex += 1
        }
    }
    expect(valueIndex == values.count, "sample count must match buffer storage")
}

func testGainZeroAndDecibelSteps() throws {
    let processor = AudioGainProcessor()
    let buffer = try floatBuffer(channels: 1)
    setSamples([0.0, 0.1, -0.1, 0.25, -0.25, 0.5, -0.5, 1.0], in: buffer)
    let original = samples(buffer)

    let zero = processor.process(buffer)
    expect(samples(buffer) == original, "0 dB must preserve finite in-range samples")
    expect(zero.clippingRatio == 0, "0 dB input must not report clipping")

    processor.gainDB = 6
    let sixDBBuffer = try floatBuffer(channels: 1)
    setSamples([0.0, 0.1, -0.1, 0.25, -0.25, 0.5, -0.5, 1.0], in: sixDBBuffer)
    _ = processor.process(sixDBBuffer)
    let sixDBSamples = samples(sixDBBuffer)
    expect(close(sixDBSamples[1], 0.19952623), "+6 dB must apply 10^(dB/20)")
    expect(close(sixDBSamples[3], 0.49881557), "+6 dB amplitude must be about twice the input")

    processor.gainDB = 12
    expect(processor.gainDB == 12, "+12 dB must be accepted")
    let twelveDBBuffer = try floatBuffer(channels: 1)
    setSamples([0.05, -0.05, 0.1, -0.1, 0.2, -0.2, 0.24, -0.24], in: twelveDBBuffer)
    _ = processor.process(twelveDBBuffer)
    expect(close(samples(twelveDBBuffer)[0], 0.19905359), "+12 dB must apply the 12 dB amplitude ratio")
    processor.gainDB = 2
    expect(processor.gainDB == 3, "gain must snap to a 3 dB step")
    processor.gainDB = -20
    expect(processor.gainDB == -6, "gain must clamp at -6 dB")
}

func testInterleavedChannelsAndClipping() throws {
    let processor = AudioGainProcessor()
    processor.gainDB = 6
    let buffer = try floatBuffer(channels: 2, interleaved: true, frames: 3)
    setSamples([0.1, -0.1, 0.6, -0.6, 0.2, -0.2], in: buffer)

    let result = processor.process(buffer)
    let actual = samples(buffer)
    expect(close(actual[0], 0.19952623) && close(actual[1], -0.19952623), "gain must cover both interleaved channels")
    expect(actual[2] == 1 && actual[3] == -1, "samples outside the valid range must be clipped")
    expect(result.clippedSamples == 2, "clipping count must include both channels")
    expect(abs(result.clippingRatio - 2.0 / 6.0) < 0.0001, "clipping ratio must use all interleaved samples")
}

func testNonFiniteAudioDoesNotLeak() throws {
    let processor = AudioGainProcessor()
    let buffer = try floatBuffer(channels: 1, frames: 4)
    setSamples([Float.nan, Float.infinity, -Float.infinity, 0.25], in: buffer)

    let result = processor.process(buffer)
    let actual = samples(buffer)
    expect(actual[0] == 0 && actual[1] == 0 && actual[2] == 0, "non-finite samples must become silence")
    expect(close(actual[3], 0.25), "finite samples must remain usable")
    expect(result.nonFiniteSamples == 3, "processor must count replaced non-finite samples")
    expect(actual.allSatisfy(\.isFinite), "processor must not output NaN or infinity")
}

func testRMSIncludesEveryInterleavedChannel() throws {
    let processor = AudioGainProcessor()
    let buffer = try floatBuffer(channels: 2, interleaved: true, frames: 2)
    setSamples([0, 0.5, 0, 0.5], in: buffer)

    let result = processor.process(buffer)
    expect(result.sampleCount == 4, "RMS sample count must include both channels")
    expect(abs(result.normalizedRMS - sqrt(0.125)) < 0.0001, "RMS must include the non-silent second channel")
}

func testVocabularyCascadeAndBoundaries() throws {
    let rules = [
        VocabularyRule(wrong: "alpha", right: "beta", sourceHistoryID: UUID()),
        VocabularyRule(wrong: "beta", right: "gamma", sourceHistoryID: UUID()),
        VocabularyRule(wrong: "AI", right: "Artificial Intelligence", sourceHistoryID: UUID())
    ]
    let corrector = VocabularyCorrector(rules: rules)
    let result = corrector.apply("alpha beta AI 中AI文")
    expect(result.text == "beta gamma Artificial Intelligence 中AI文", "replacement must be single pass with full Unicode word boundaries")
}

func testLongestRuleAndCasePolicy() {
    let corrector = VocabularyCorrector(rules: [
        VocabularyRule(wrong: "new york", right: "NYC", sourceHistoryID: UUID()),
        VocabularyRule(wrong: "new", right: "Old", sourceHistoryID: UUID())
    ])
    expect(corrector.apply("New York new york NEW").text == "NYC NYC Old", "matching must ignore case and output the saved replacement spelling")
}

func testChineseRulesRequireConfirmedBoundary() {
    let blocked = VocabularyRule(wrong: "小明", right: "曉明", sourceHistoryID: UUID())
    let allowed = VocabularyRule(wrong: "小明", right: "曉明", sourceHistoryID: UUID(), chineseBoundaryConfirmed: true)
    expect(VocabularyCorrector(rules: [blocked]).apply("小明來了").text == "小明來了", "Chinese rules must stay inactive without explicit boundary confirmation")
    expect(VocabularyCorrector(rules: [allowed]).apply("小明來了").text == "曉明來了", "confirmed Chinese rules must apply")
}

func testRulePersistenceDeleteUndoAndSourceHistory() throws {
    let suiteName = "TypelessCoreAIGainAndTextTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let historyID = UUID()
    let store = VocabularyRuleStore(defaults: defaults, storageKey: "rules")
    let rule = store.addRule(wrong: "typless", right: "Typeless", sourceHistoryID: historyID)
    expect(rule?.sourceHistoryID == historyID, "rule must keep its source history ID")
    expect(store.rules.first?.isEnabled == true, "new rules must start enabled")

    let reloaded = VocabularyRuleStore(defaults: defaults, storageKey: "rules")
    expect(reloaded.rules.first?.id == rule?.id, "rules must survive reload")
    expect(reloaded.setEnabled(ruleID: rule!.id, isEnabled: false), "rule enable state must be editable")
    expect(reloaded.apply("typless").text == "typless", "disabled rules must not apply")
    expect(reloaded.setEnabled(ruleID: rule!.id, isEnabled: true), "rule can be enabled again")
    expect(reloaded.delete(ruleID: rule!.id), "delete must remove a rule")
    expect(reloaded.rules.isEmpty, "deleted rule must not apply")
    expect(reloaded.undoLastDelete()?.id == rule?.id, "last deletion must be undoable")
    expect(reloaded.apply("typless").text == "Typeless", "undo must restore the rule")
}

func testPunctuationValidationProtectsMeaningAndControls() {
    let validator = PunctuationRefinementValidator()
    let preservedDecimal = validator.validate(original: "今天3.14公斤", refined: "今天，3.14公斤。")
    expect(preservedDecimal.isValid, "added punctuation must preserve decimals: \(String(describing: preservedDecimal.failure))")
    expect(!validator.validate(original: "今天3.14公斤", refined: "今天，314公斤。").isValid, "decimal points must not be removed")
    expect(validator.validate(original: "-5 不要改", refined: "-5， 不要改。").isValid, "original minus and negation must survive")
    expect(!validator.validate(original: "-5 不要改", refined: "5，改。").isValid, "minus and negation changes must be rejected")
    expect(!validator.validate(original: "5", refined: "-5").isValid, "a new minus sign must be rejected")
    expect(!validator.validate(original: "5", refined: "+5").isValid, "a new plus sign must be rejected")
    expect(!validator.validate(original: "12 30", refined: "12: 30").isValid, "a new time or ratio colon must be rejected")
    expect(validator.validate(original: "你好世界", refined: "你，好世界。").isValid, "punctuation between Chinese characters must be allowed")
    expect(validator.validate(original: "Hello world", refined: "Hello, world!").isValid, "punctuation edits must be allowed")
    expect(!validator.validate(original: "Hello", refined: "Hello world").isValid, "added words must be rejected")
    expect(!validator.validate(original: "Hello", refined: "Hello<|assistant|>").isValid, "control markers must be rejected")
    expect(!validator.validate(original: "Hello", refined: " \n ").isValid, "empty outputs and control characters must be rejected")
}

func testHesitationCleanupMatchesBackendRules() {
    expect(TextCleanup.removingHesitations("嗯，我想買咖啡。") == "我想買咖啡。", "leading hesitation and punctuation must be removed")
    expect(TextCleanup.removingHesitations("呃，嗯、我想去。") == "我想去。", "adjacent hesitation marks must collapse like backend cleanup")
    expect(TextCleanup.removingHesitations("我就是想要這個") == "我就是想要這個", "normal phrase words must remain")
    expect(TextCleanup.removingHesitations("這個嗯很好") == "這個嗯很好", "a hesitation token without backend boundaries must remain")
}

final class AsyncTestValueBox {
    private let lock = NSLock()
    private var storedValue: String?

    func set(_ value: String?) {
        lock.lock()
        storedValue = value
        lock.unlock()
    }

    var value: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedValue
    }
}

func nonCooperativeLateValue() async -> String {
    await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
            continuation.resume(returning: "late")
        }
    }
}

func testAsyncTimeoutDoesNotWaitForLateWork() {
    let completed = DispatchSemaphore(value: 0)
    let box = AsyncTestValueBox()
    let start = Date()
    Task {
        let result = await AsyncTimeout.run(timeoutNanoseconds: 20_000_000) {
            await nonCooperativeLateValue()
        }
        box.set(result)
        completed.signal()
    }

    expect(completed.wait(timeout: .now() + 0.3) == .success, "timeout must return while non-cooperative work is still running")
    expect(box.value == nil, "timed out work must fall back without a late value")
    expect(Date().timeIntervalSince(start) < 0.3, "timeout must not wait for the model operation")
}

func testAsyncTimeoutRespondsToParentCancellation() {
    let completed = DispatchSemaphore(value: 0)
    let box = AsyncTestValueBox()
    let start = Date()
    let task = Task {
        let result = await AsyncTimeout.run(timeoutNanoseconds: 1_000_000_000) {
            await nonCooperativeLateValue()
        }
        box.set(result)
        completed.signal()
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) {
        task.cancel()
    }

    expect(completed.wait(timeout: .now() + 0.3) == .success, "parent cancellation must release the pending refinement")
    expect(box.value == nil, "cancellation must use the input fallback")
    expect(Date().timeIntervalSince(start) < 0.3, "parent cancellation must not wait for the model operation")
}

try testGainZeroAndDecibelSteps()
try testInterleavedChannelsAndClipping()
try testNonFiniteAudioDoesNotLeak()
try testRMSIncludesEveryInterleavedChannel()
try testVocabularyCascadeAndBoundaries()
testLongestRuleAndCasePolicy()
testChineseRulesRequireConfirmedBoundary()
try testRulePersistenceDeleteUndoAndSourceHistory()
testPunctuationValidationProtectsMeaningAndControls()
testHesitationCleanupMatchesBackendRules()
testAsyncTimeoutDoesNotWaitForLateWork()
testAsyncTimeoutRespondsToParentCancellation()
func testPreviewPunctuation() {
    let prefix = "我們明天上午開會。"
    let tail = "改到三點半"
    let full = prefix + tail
    var plan = PreviewPunctuation()
    expect(plan.observe("我們明天上午開會") == nil, "no boundary")
    expect(plan.observe("我們今天上午開會。") == nil, "first observation")
    expect(plan.observe(prefix) == nil, "revision replaces candidate")
    expect(plan.observe(full) == prefix, "stable prefix")
    expect(plan.observe(full) == nil, "one request per recording")
    let ready = PunctuationRefinementOutcome(inputText: prefix, text: "我們明天，上午開會。", wasRefined: true)
    typealias Match = PreviewPunctuation.Match
    expect(Match(ready, final: "改過" + full) == nil, "reject revised transcript")
    let match = Match(ready, final: full)!
    expect(match.tail == tail, "preserve last character")
    let result = match.combine(.init(inputText: tail, text: tail + "！", wasRefined: true))
    expect(result.text == ready.text + tail + "！", "join punctuation")
    expect(match.combine(nil).text == full, "missing suffix must not drop words")
    expect(match.combine(.init(inputText: tail, text: "改到三點", wasRefined: true)).text == full,
           "validate complete output")
    expect(match.combine(.init(inputText: tail, text: tail, wasRefined: false, failure: .timeout)).text == full,
           "timeout preserves whole original")
    expect(Match(ready, final: prefix + " ")!.combine(nil).text == ready.text + " ", "keep trailing space")
    plan = PreviewPunctuation()
    expect(plan.observe(full) == nil, "fresh recording cannot use a cancelled candidate")
    var breeze = PreviewPunctuation()
    let phrase = "今天下午三點我們一起測試語音辨識"
    expect(breeze.observe("短句", completedSegment: true) == nil, "too short to speculate")
    expect(breeze.observe(phrase, completedSegment: true) == phrase, "Breeze can omit punctuation")
    expect(breeze.observe(full, completedSegment: true) == nil, "only one speculative call")
}
testPreviewPunctuation()
print("TypelessCoreAIGainAndTextTests passed")

func testSnippetWholeUtteranceAndBoundaries() {
    let mail = Snippet(trigger: "我的信箱", expansion: "schsu@example.com")
    let block = Snippet(trigger: "會議連結", expansion: "線上會議\nhttps://example.com/room/42\n密碼 1234")
    let sign = Snippet(trigger: "sig", expansion: "Best regards,\nSC Hsu")
    let expander = SnippetExpander(snippets: [mail, block, sign])

    let whole = expander.apply("我的信箱。")
    expect(whole.text == "schsu@example.com", "a lone trigger must expand verbatim")
    expect(whole.expandedIDs == [mail.id], "the matched snippet must be reported")
    expect(expander.apply(" 會議連結 ").text == block.expansion, "multi-line expansion must keep newlines")
    expect(expander.apply("我的信箱？？").text == "schsu@example.com", "trailing punctuation must be ignored")
    expect(expander.apply("SIG").text == sign.expansion, "whole-utterance match ignores case")

    // In-sentence ASCII matching keeps the vocabulary word-boundary rule.
    expect(expander.apply("請在 sig 後面簽名").text == "請在 Best regards,\nSC Hsu 後面簽名",
           "an ASCII trigger expands as a complete word")
    expect(expander.apply("design 文件").text == "design 文件", "sig must not match inside design")

    // An unconfirmed Chinese trigger stays literal inside a sentence.
    expect(expander.apply("請用我的信箱寄給我").text == "請用我的信箱寄給我",
           "an unconfirmed Chinese trigger must not expand mid-sentence")
    let confirmed = SnippetExpander(snippets: [
        Snippet(trigger: "我的信箱", expansion: "schsu@example.com", chineseBoundaryConfirmed: true)
    ])
    expect(confirmed.apply("請用我的信箱寄給我").text == "請用schsu@example.com寄給我",
           "a confirmed Chinese trigger expands mid-sentence")

    // The longest enabled trigger wins at the same position.
    let longest = SnippetExpander(snippets: [
        Snippet(trigger: "會議", expansion: "MEET", chineseBoundaryConfirmed: true),
        Snippet(trigger: "會議連結", expansion: "https://example.com/room/42", chineseBoundaryConfirmed: true)
    ])
    expect(longest.apply("請看會議連結然後回覆").text == "請看https://example.com/room/42然後回覆",
           "the longest trigger must win at the same position")

    let disabled = SnippetExpander(snippets: [
        Snippet(trigger: "我的信箱", expansion: "schsu@example.com", isEnabled: false)
    ])
    expect(disabled.apply("我的信箱").text == "我的信箱", "a disabled snippet must not expand")
    expect(disabled.apply("我的信箱").expandedIDs.isEmpty, "a disabled snippet reports no expansion")
    expect(SnippetExpander(snippets: []).apply("我的信箱").text == "我的信箱", "no snippets means no change")
}

func testSnippetValidationAndPersistence() {
    let suiteName = "TypelessCoreAIGainAndTextTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let store = SnippetStore(defaults: defaults, storageKey: "snippets")
    expect(!store.hasUnreadableData, "a first run has no stored bytes to fail on")

    expect(store.validate(trigger: "  ", expansion: "x") == .emptyTrigger, "a blank trigger must be refused")
    expect(store.validate(trigger: "x", expansion: " \n ") == .emptyExpansion, "a blank expansion must be refused")

    guard case .success(let saved) = store.add(trigger: " 我的信箱 ", expansion: "schsu@example.com") else {
        fatalError("a valid snippet must save")
    }
    expect(saved.trigger == "我的信箱", "the trigger must be stored without surrounding spaces")
    expect(saved.isEnabled, "a new snippet must start enabled")
    expect(store.validate(trigger: "我的信箱", expansion: "y") == .duplicateTrigger,
           "a duplicate trigger must be refused")
    expect(store.validate(trigger: "我的信箱", expansion: "y", editingID: saved.id) == nil,
           "editing a snippet must not collide with itself")
    if case .failure(let error) = store.add(trigger: "我的信箱", expansion: "y") {
        expect(error == .duplicateTrigger, "add must report the duplicate")
    } else {
        fatalError("a duplicate trigger must not be added")
    }
    expect(store.snippets.count == 1, "a refused snippet must not be stored")

    let reloaded = SnippetStore(defaults: defaults, storageKey: "snippets")
    expect(reloaded.snippets.first?.id == saved.id, "snippets must survive reload")
    expect(reloaded.apply("我的信箱").text == "schsu@example.com", "a reloaded snippet must expand")
    var edited = saved
    edited.expansion = "sc@example.com"
    expect(reloaded.update(edited) == nil, "a valid edit must save")
    expect(reloaded.apply("我的信箱").text == "sc@example.com", "an edit must take effect")
    expect(reloaded.setEnabled(id: saved.id, isEnabled: false), "a snippet can be disabled")
    expect(reloaded.apply("我的信箱").expandedIDs.isEmpty, "a disabled snippet must not expand")
    expect(reloaded.delete(id: saved.id), "a snippet can be deleted")
    expect(reloaded.snippets.isEmpty, "a deleted snippet must be gone")

    // Unreadable stored bytes must disable expansion without destroying them.
    defaults.set(Data("not json".utf8), forKey: "snippets")
    let broken = SnippetStore(defaults: defaults, storageKey: "snippets")
    expect(broken.hasUnreadableData, "unreadable bytes must be reported")
    expect(broken.snippets.isEmpty, "unreadable bytes must not produce snippets")
    expect(broken.apply("我的信箱").text == "我的信箱", "dictation must continue without snippets")
    expect(defaults.data(forKey: "snippets") == Data("not json".utf8),
           "unreadable bytes must be preserved for the user")
    expect(broken.validate(trigger: "x", expansion: "y") == .storageUnreadable,
           "unreadable data must refuse new snippets instead of hiding them")
    if case .failure(let failure) = broken.add(trigger: "x", expansion: "y") {
        expect(failure == .storageUnreadable, "add must report the storage defect")
    } else {
        fatalError("add must not report success while nothing is stored")
    }
    expect(!broken.delete(id: UUID()), "unreadable data must refuse deletion")
    expect(!broken.setEnabled(id: UUID(), isEnabled: false), "unreadable data must refuse edits")
    expect(defaults.data(forKey: "snippets") == Data("not json".utf8),
           "a refused change must leave the stored bytes alone")
}
testSnippetWholeUtteranceAndBoundaries()
testSnippetValidationAndPersistence()

func testContextPrivacyPolicyRefusesEveryUnsafeCase() {
    let excluded = ContextPrivacyPolicy.excludedBundleIDs(
        fromStoredList: " com.1password.1password \n\n com.example.vault \n"
    )
    expect(excluded == ["com.1password.1password", "com.example.vault"],
           "the exclusion list must ignore blank lines and surrounding spaces")

    func request(
        isEnabled: Bool = true,
        isNativeSpeechModel: Bool = true,
        isDictationRole: Bool = true,
        isHistoryRetry: Bool = false,
        hasField: Bool = true,
        hasSelectionRange: Bool = true,
        secureInputActive: Bool = false,
        isSecureField: Bool = false,
        bundleIdentifier: String? = "com.apple.TextEdit",
        fieldRole: String? = "AXTextArea"
    ) -> ContextReadRequest {
        ContextReadRequest(
            isEnabled: isEnabled, isNativeSpeechModel: isNativeSpeechModel,
            isDictationRole: isDictationRole, isHistoryRetry: isHistoryRetry,
            hasField: hasField, hasSelectionRange: hasSelectionRange,
            secureInputActive: secureInputActive, isSecureField: isSecureField,
            bundleIdentifier: bundleIdentifier, fieldRole: fieldRole
        )
    }
    func decide(_ value: ContextReadRequest) -> ContextReadDecision {
        ContextPrivacyPolicy.decide(value, excludedBundleIDs: excluded)
    }

    expect(decide(request()) == .allowed, "an ordinary text area must be allowed")
    expect(decide(request(isEnabled: false)) == .featureOff, "the switch must stop the read")
    expect(decide(request(isNativeSpeechModel: false)) == .notNativeModel,
           "only the native recognizer can use the terms")
    expect(decide(request(isDictationRole: false)) == .notDictation, "other hotkeys must not read")
    expect(decide(request(isHistoryRetry: true)) == .historyRetry, "a retry has no live field")
    expect(decide(request(secureInputActive: true)) == .secureInput, "secure input must stop the read")
    expect(decide(request(isSecureField: true)) == .secureField, "a password field must stop the read")
    expect(decide(request(hasField: false)) == .noTarget, "no field means no read")
    expect(decide(request(hasSelectionRange: false)) == .noTarget, "no cursor means no read")
    expect(decide(request(bundleIdentifier: nil)) == .unknownApp,
           "an unidentifiable app must not be read")
    expect(decide(request(bundleIdentifier: "com.example.vault")) == .excludedApp,
           "an excluded app must not be read")
    expect(decide(request(fieldRole: "AXWebArea")) == .unsupportedRole,
           "an unsupported role must not be read")
    expect(decide(request(fieldRole: nil)) == .unsupportedRole, "an unknown role must not be read")
    expect(ContextPrivacyPolicy.defaultExcludedBundleIDs.contains("com.1password.1password"),
           "password managers must be excluded by default")
}

func testContextTermExtractionOrdersTermsNearestTheCursor() {
    let text = "會議紀錄由陳怡君整理。專案代號 TypelessCoreAI 與 breeze_asr_25 都要保留。最後確認人是林志明"
    let terms = ContextTermExtractor.extract(from: text)
    expect(!terms.isEmpty, "a paragraph must produce candidate terms")
    expect(terms.contains("林志明"), "a name next to the cursor must be kept")
    expect(terms.contains("TypelessCoreAI"), "an identifier must be kept")
    expect(terms.contains("breeze_asr_25"), "an identifier with underscores must be kept")
    guard let near = terms.firstIndex(of: "林志明"), let far = terms.firstIndex(of: "TypelessCoreAI") else {
        fatalError("both terms must be present")
    }
    expect(near < far, "terms nearest the cursor must come first")
    expect(terms.contains("陳怡君"), "a name further from the cursor must still be kept")
    expect(terms.allSatisfy { $0.count >= 2 }, "single characters are never offered as hints")
    expect(terms.count <= ContextTermExtractor.maxCandidateTerms, "the candidate cap must hold")

    // A single appearance is enough, and ordinary lowercase words are kept.
    expect(ContextTermExtractor.extract(from: "the quick brown fox").contains("quick"),
           "a lowercase word must be accepted")
    expect(ContextTermExtractor.extract(from: "a b c").isEmpty,
           "single letters are not useful hints")
    expect(ContextTermExtractor.extract(from: "").isEmpty, "empty text produces no terms")
    expect(ContextTermExtractor.extract(from: text, maxTerms: 3).count <= 3, "the cap must hold")

    // Only the last 600 characters can ever be considered.
    let long = String(repeating: "甲", count: 1000) + "蘇智賢"
    expect(ContextTermExtractor.extract(from: long).contains("蘇智賢"),
           "the text nearest the cursor must survive the 600-character bound")
}
testContextPrivacyPolicyRefusesEveryUnsafeCase()
testContextTermExtractionOrdersTermsNearestTheCursor()

func testCommandRewriteValidatorProtectsTheSelection() {
    let validator = CommandResultValidator()
    let source = "我們下午三點在 3 樓會議室討論 https://example.com/plan 的細節"

    func check(_ candidate: String, instruction: String = "改短一點")
        -> Result<String, CommandRewriteFailure> {
        validator.validate(original: source, instruction: instruction, candidate: candidate)
    }

    guard case .success(let accepted) = check("下午三點在 3 樓會議室討論 https://example.com/plan") else {
        fatalError("a faithful rewrite must be accepted")
    }
    expect(accepted.contains("https://example.com/plan"), "the accepted text must keep the address")

    if case .success = check("   ") { fatalError("blank output must be refused") }
    expect(check("").failureReason == .emptyOutput, "empty output must be refused")
    expect(check(source).failureReason == .unchanged, "unchanged output must be refused")
    expect(check("以下是改寫：下午三點開會 3 https://example.com/plan").failureReason == .instructionLeak,
           "a preamble must be refused")
    expect(check("```\n下午三點 3 https://example.com/plan\n```").failureReason == .instructionLeak,
           "a code block is refused outright, not unwrapped")
    expect(check("「3 樓」改成三樓 https://example.com/plan 請確認").failureReason == nil,
           "quotation marks the model kept must not be stripped away")
    expect(check("下午三點在樓上會議室討論 https://example.com/plan").failureReason == .lostNumberOrURL,
           "a dropped number must be refused")
    expect(check("下午三點在 3 樓會議室討論細節").failureReason == .lostNumberOrURL,
           "a dropped address must be refused")
    expect(check(String(repeating: "很長的改寫 3 https://example.com/plan ", count: 20)).failureReason
           == .lengthOutOfRange, "an output over three times the source must be refused")
    expect(check("3").failureReason == .lengthOutOfRange,
           "an output far shorter than the source needs a summary instruction")
    expect(check("3 樓 https://example.com/plan", instruction: "幫我摘要").failureReason == nil,
           "a summary instruction allows a much shorter result")
    expect(validator.validate(original: source, instruction: "  ", candidate: "下午三點 3 https://example.com/plan")
           .failureReason == .emptyInstruction, "an empty instruction must be refused")

    // Full-width digits count as the same number.
    let widened = validator.validate(
        original: "費用 3000 元",
        instruction: "改正式一點",
        candidate: "費用為 ３０００ 元整"
    )
    expect(widened.failureReason == nil, "a full-width number must count as preserved")

    expect(CommandRewriteFailure.timeout.note.hasSuffix("選取文字未變更。"),
           "every failure must say the document was left alone")
    expect(CommandResultValidator.maxSelectionLength == 4000, "the selection cap is part of the contract")

    // A short selection must not be replaced by a long answer.
    let shortSource = CommandResultValidator()
    expect(shortSource.validate(
        original: "好",
        instruction: "寫一篇",
        candidate: String(repeating: "很長的文章", count: 40)
    ).failureReason == .lengthOutOfRange, "a short selection must not be buried by a long answer")
    expect(shortSource.validate(
        original: "好",
        instruction: "改正式一點",
        candidate: "沒問題，請依指示辦理"
    ).failureReason == nil, "a reasonable rewrite of a short selection is accepted")
}

extension Result where Success == String, Failure == CommandRewriteFailure {
    var failureReason: CommandRewriteFailure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}
testCommandRewriteValidatorProtectsTheSelection()

/// Spacing only adds spaces, and adding them twice changes nothing.
func testCJKLatinSpacing() {
    expect(insertingCJKLatinSpaces("我用Swift寫了3個檔案放在GitHub上")
           == "我用 Swift 寫了 3 個檔案放在 GitHub 上",
           "a space is inserted at every CJK/Latin boundary")
    expect(insertingCJKLatinSpaces("我用 Swift 寫了 3 個檔案")
           == "我用 Swift 寫了 3 個檔案",
           "text that already has the spaces is unchanged")
    let once = insertingCJKLatinSpaces("用Swift與Python")
    expect(insertingCJKLatinSpaces(once) == once, "the function is idempotent")
    expect(insertingCJKLatinSpaces("") == "", "empty text is unchanged")
    expect(insertingCJKLatinSpaces("全部都是中文") == "全部都是中文", "pure Chinese is unchanged")
    expect(insertingCJKLatinSpaces("all latin text 123") == "all latin text 123",
           "pure Latin text is unchanged")
    expect(insertingCJKLatinSpaces("他說：Swift很好") == "他說：Swift 很好",
           "a full-width colon already separates, so no space is added before Swift")
    expect(insertingCJKLatinSpaces("檔案(main.swift)在這") == "檔案(main.swift)在這",
           "brackets are not a CJK/Latin boundary")
    expect(insertingCJKLatinSpaces("日本語とSwift") == "日本語と Swift", "kana counts as CJK")
    expect(
        insertingCJKLatinSpaces("換行\nSwift") == "換行\nSwift",
        "a line break already separates the two scripts"
    )
    let input = "我用Swift寫了3個檔案"
    let spaced = insertingCJKLatinSpaces(input)
    expect(spaced.replacingOccurrences(of: " ", with: "") == input,
           "removing the inserted spaces returns the original text")
}
testCJKLatinSpacing()

/// Boundary cases found in review of A-064.
func testCJKSpacingBoundaries() {
    expect(insertingCJKLatinSpaces("中é文") == "中 é 文", "accented Latin letters count as Latin")
    expect(insertingCJKLatinSpaces("喝café好") == "喝 café 好", "a whole accented word is spaced once")
    expect(insertingCJKLatinSpaces("A゠B") == "A゠B",
           "the katakana double hyphen is punctuation, not kana")
    expect(insertingCJKLatinSpaces("A・B") == "A・B",
           "the katakana middle dot is punctuation, not kana")
    expect(insertingCJKLatinSpaces("溫度25×30公分") == "溫度 25×30 公分",
           "the multiplication sign is not a Latin letter")
}
testCJKSpacingBoundaries()
