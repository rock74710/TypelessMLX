import Foundation
import TypelessCoreAISpeechBackendPolicy

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError(message)
    }
}

func testExactTaiwanLocaleMatch() {
    let requested = Locale(identifier: "zh-TW")
    let taiwan = Locale(identifier: "zh-TW")
    let supported = [
        Locale(identifier: "zh-CN"),
        taiwan,
        Locale(identifier: "en-US")
    ]

    expect(
        SpeechBackendPolicy.exactSupportedLocale(requested: requested, supported: supported) == taiwan,
        "zh-TW should match the exact supported locale"
    )
}

func testOtherChineseRegionsDoNotMatchTaiwan() {
    let requested = Locale(identifier: "zh-TW")

    expect(
        SpeechBackendPolicy.exactSupportedLocale(
            requested: requested,
            supported: [Locale(identifier: "zh-CN")]
        ) == nil,
        "zh-CN must not be treated as zh-TW"
    )
    expect(
        SpeechBackendPolicy.exactSupportedLocale(
            requested: requested,
            supported: [Locale(identifier: "zh-HK")]
        ) == nil,
        "zh-HK must not be treated as zh-TW"
    )
}

func testModernAvailabilityAndLocaleGate() {
    let requested = Locale(identifier: "zh-TW")
    let supported = [Locale(identifier: "zh-TW")]

    expect(
        SpeechBackendPolicy.shouldUseModern(
            isAvailable: true,
            requested: requested,
            supported: supported
        ),
        "an available modern backend with an exact locale should be selected"
    )
    expect(
        !SpeechBackendPolicy.shouldUseModern(
            isAvailable: false,
            requested: requested,
            supported: supported
        ),
        "an unavailable modern backend should fall back to legacy"
    )
    expect(
        !SpeechBackendPolicy.shouldUseModern(
            isAvailable: true,
            requested: requested,
            supported: [Locale(identifier: "zh-CN")]
        ),
        "an unsupported exact locale should fall back to legacy"
    )
}

func testLocaleNormalizationIsCaseAndSeparatorStableButStrict() {
    let requested = Locale(identifier: "zh-TW")
    expect(
        SpeechBackendPolicy.exactSupportedLocale(
            requested: requested,
            supported: [Locale(identifier: "zh_tw")]
        ) != nil,
        "BCP-47 case and legacy separator spelling should normalize consistently"
    )
    expect(
        SpeechBackendPolicy.exactSupportedLocale(
            requested: requested,
            supported: [Locale(identifier: "zh-Hant-TW")]
        ) == nil,
        "a locale with an additional script subtag must not be substituted"
    )
}

func testContextualStringNormalization() {
    let longTerm = String(repeating: "語", count: 81)
    let normalized = SpeechBackendPolicy.normalizedContextualStrings(
        ["  Apple  ", "", "Apple", "\n", "Breeze", longTerm, "Whisper"],
        maxCount: 4,
        maxLength: 80
    )

    expect(
        normalized == ["Apple", "Breeze", String(longTerm.prefix(80)), "Whisper"],
        "contextual strings should trim, deduplicate, truncate, and preserve order"
    )
    expect(
        normalized.allSatisfy { $0.count <= 80 },
        "each contextual string should obey the length cap"
    )

    let capped = SpeechBackendPolicy.normalizedContextualStrings(
        ["one", "two", "three"],
        maxCount: 2,
        maxLength: 80
    )
    expect(capped == ["one", "two"], "contextual strings should obey the count cap")
    expect(
        SpeechBackendPolicy.normalizedContextualStrings(["ignored"], maxCount: 0) == [],
        "a non-positive count cap should produce no context"
    )
}

testExactTaiwanLocaleMatch()
testOtherChineseRegionsDoNotMatchTaiwan()
testModernAvailabilityAndLocaleGate()
testLocaleNormalizationIsCaseAndSeparatorStableButStrict()
testContextualStringNormalization()

func testDictionaryKeepsPriorityOverContextTerms() {
    let dictionary = ["TypelessCoreAI", "Breeze-ASR"]
    let merged = SpeechBackendPolicy.mergedContextualStrings(
        dictionary: dictionary, field: ["林志明", "TypelessCoreAI"]
    )
    expect(Array(merged.prefix(2)) == dictionary, "the user dictionary must come first")
    expect(merged.count == 3, "a duplicate field term must not be added twice")

    let full = (1...40).map { "term\($0)" }
    let capped = SpeechBackendPolicy.mergedContextualStrings(dictionary: full, field: ["林志明"])
    expect(capped == full, "a full dictionary must not be displaced by field terms")
    expect(SpeechBackendPolicy.mergedContextualStrings(dictionary: [], field: []).isEmpty,
           "no terms means an empty request")
}

func testFieldTermsTravelOnlyWithOnDeviceRecognition() {
    let dictionary = ["TypelessCoreAI"]
    let field = ["林志明"]

    let allowed = SpeechBackendPolicy.legacyRequestPlan(
        dictionary: dictionary, field: field, supportsOnDeviceRecognition: true
    )
    expect(allowed.requiresOnDeviceRecognition, "field terms require on-device recognition")
    expect(allowed.contextualStrings == dictionary + field, "both sources reach the request")

    let refused = SpeechBackendPolicy.legacyRequestPlan(
        dictionary: dictionary, field: field, supportsOnDeviceRecognition: false
    )
    expect(!refused.requiresOnDeviceRecognition, "without on-device support nothing is forced")
    expect(refused.contextualStrings == dictionary, "field terms are dropped, the dictionary stays")

    let noField = SpeechBackendPolicy.legacyRequestPlan(
        dictionary: dictionary, field: [], supportsOnDeviceRecognition: true
    )
    expect(!noField.requiresOnDeviceRecognition,
           "with context awareness off the request is unchanged")
    expect(noField.contextualStrings == dictionary, "the dictionary is sent as before")
}
testDictionaryKeepsPriorityOverContextTerms()
testFieldTermsTravelOnlyWithOnDeviceRecognition()
print("TypelessCoreAISpeechBackendPolicyTests passed")
