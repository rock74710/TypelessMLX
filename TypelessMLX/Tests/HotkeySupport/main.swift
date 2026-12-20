import Foundation
import TypelessCoreAIHotkeySupport

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fatalError(message)
    }
}

func testSupportedMappings() {
    let expected: [(Int, HotkeyModifier, HotkeySide, String)] = [
        (58, .option, .left, "Left ⌥ Option"),
        (61, .option, .right, "Right ⌥ Option"),
        (55, .command, .left, "Left ⌘ Command"),
        (54, .command, .right, "Right ⌘ Command"),
        (59, .control, .left, "Left ⌃ Control"),
        (62, .control, .right, "Right ⌃ Control"),
        (56, .shift, .left, "Left ⇧ Shift"),
        (60, .shift, .right, "Right ⇧ Shift")
    ]

    expect(
        HotkeyDefinition.supportedDefinitions.count == expected.count,
        "all eight single-modifier mappings should be present"
    )

    for (keyCode, modifier, side, displayName) in expected {
        guard let definition = HotkeyDefinition.definition(forKeyCode: keyCode) else {
            fatalError("missing supported key code \(keyCode)")
        }
        expect(definition.modifier == modifier, "wrong modifier for key code \(keyCode)")
        expect(definition.side == side, "wrong side for key code \(keyCode)")
        expect(definition.displayName == displayName, "wrong display name for key code \(keyCode)")
        expect(HotkeyDefinition.isSupportedKeyCode(keyCode), "key code \(keyCode) should be supported")
    }
}

func testInvalidValuesFallBackToRightOption() {
    for invalidKeyCode in [-1, 0, 1, 57, 63, 1000] {
        expect(
            HotkeyDefinition.definition(forKeyCode: invalidKeyCode) == nil,
            "key code \(invalidKeyCode) should not be supported"
        )
        expect(
            HotkeyDefinition.sanitizedKeyCode(invalidKeyCode) == HotkeyDefinition.defaultDefinition.keyCode,
            "invalid key code \(invalidKeyCode) should fall back to Right Option"
        )
        expect(
            HotkeyDefinition.sanitizedDefinition(forKeyCode: invalidKeyCode) == HotkeyDefinition.defaultDefinition,
            "invalid key code \(invalidKeyCode) should use the default definition"
        )
    }
}

func state(for modifier: HotkeyModifier, isDown: Bool) -> HotkeyModifierState {
    switch modifier {
    case .option: return HotkeyModifierState(option: isDown)
    case .command: return HotkeyModifierState(command: isDown)
    case .control: return HotkeyModifierState(control: isDown)
    case .shift: return HotkeyModifierState(shift: isDown)
    }
}

func testKeyDownAndKeyUpTransitions() {
    for definition in HotkeyDefinition.supportedDefinitions {
        let down = state(for: definition.modifier, isDown: true)
        let up = state(for: definition.modifier, isDown: false)

        expect(definition.isKeyDown(for: down), "key-down should be true for \(definition.displayName)")
        expect(!definition.isKeyDown(for: up), "key-up should be false for \(definition.displayName)")
        expect(definition.transition(for: down) == .keyDown, "wrong key-down transition")
        expect(definition.transition(for: up) == .keyUp, "wrong key-up transition")
        expect(
            definition.matches(keyCode: definition.keyCode, state: down),
            "matching key code and key-down state should match"
        )
        expect(
            !definition.matches(keyCode: definition.keyCode + 1, state: down),
            "a different key code should not match"
        )
    }
}

func testModifierFlagRawValueMapping() {
    let state = HotkeyModifierState(
        eventModifierFlagsRawValue:
            HotkeyModifierState.optionFlagRawValue
            | HotkeyModifierState.commandFlagRawValue
            | HotkeyModifierState.controlFlagRawValue
            | HotkeyModifierState.shiftFlagRawValue
    )
    expect(state.option, "Option raw flag should map to option")
    expect(state.command, "Command raw flag should map to command")
    expect(state.control, "Control raw flag should map to control")
    expect(state.shift, "Shift raw flag should map to shift")

    let empty = HotkeyModifierState(eventModifierFlagsRawValue: 0)
    expect(!empty.option && !empty.command && !empty.control && !empty.shift, "empty flags should be unpressed")
}

func testHoldReleaseDuringPreparationCancelsLateStart() {
    var state = HoldHotkeyState()
    expect(state.startPreparation() == .startPreparation, "hold press should start preparation")
    expect(state.release() == .cancelPreparation, "release during preparation should cancel it")
    expect(state.preparationCompleted() == .ignore, "late preparation must not start recording")
    expect(state.release() == .ignore, "a cancelled hold should not stop a recording")

    expect(state.startPreparation() == .startPreparation, "a new hold should start preparation")
    expect(state.preparationCompleted() == .beginRecording, "ready preparation should begin recording")
    expect(state.release() == .stopRecording, "release after recording should stop and transcribe")
}

func testTranslationHotkeySanitization() {
    let primary = HotkeyDefinition.defaultDefinition.keyCode
    let disabled = HotkeyDefinition.translationDisabledKeyCode

    expect(disabled == 0, "disabled translation hotkey should be key code 0")
    expect(
        !HotkeyDefinition.isSupportedKeyCode(disabled),
        "the disabled sentinel must never be a real modifier"
    )

    for invalid in [-1, 0, 1, 57, 63, 1000] {
        expect(
            HotkeyDefinition.sanitizedTranslationKeyCode(invalid, primaryKeyCode: primary) == disabled,
            "unsupported translation key code \(invalid) should disable the translation hotkey"
        )
    }

    expect(
        HotkeyDefinition.sanitizedTranslationKeyCode(primary, primaryKeyCode: primary) == disabled,
        "the translation hotkey must not reuse the dictation hotkey"
    )

    for candidate in HotkeyDefinition.supportedDefinitions.map(\.keyCode) where candidate != primary {
        expect(
            HotkeyDefinition.sanitizedTranslationKeyCode(candidate, primaryKeyCode: primary) == candidate,
            "a supported distinct key code \(candidate) should be kept"
        )
    }

    expect(
        HotkeyDefinition.translationDefinition(forKeyCode: disabled, primaryKeyCode: primary) == nil,
        "a disabled translation hotkey resolves to no definition"
    )
    expect(
        HotkeyDefinition.translationDefinition(forKeyCode: 54, primaryKeyCode: primary)?.keyCode == 54,
        "Right Command should resolve while Right Option is the dictation hotkey"
    )
}

/// Selecting a translation language with no hotkey assigned must produce a
/// usable key, never the dictation key.
func testDefaultTranslationKeyCode() {
    for primary in HotkeyDefinition.supportedDefinitions.map(\.keyCode) {
        let suggested = HotkeyDefinition.defaultTranslationKeyCode(primaryKeyCode: primary)
        expect(suggested != primary, "the suggestion must differ from the dictation hotkey \(primary)")
        expect(
            HotkeyDefinition.isSupportedKeyCode(suggested),
            "the suggestion \(suggested) must be a supported modifier"
        )
        expect(
            HotkeyDefinition.sanitizedTranslationKeyCode(suggested, primaryKeyCode: primary) == suggested,
            "the suggestion must survive sanitization"
        )
    }

    expect(
        HotkeyDefinition.defaultTranslationKeyCode(primaryKeyCode: 61) == 54,
        "Right Option dictation should suggest Right Command"
    )
    expect(
        HotkeyDefinition.defaultTranslationKeyCode(primaryKeyCode: 54) == 61,
        "Right Command dictation should suggest Right Option"
    )
    expect(
        HotkeyDefinition.defaultTranslationKeyCode(primaryKeyCode: 999) == 54,
        "an invalid dictation key code still yields a usable suggestion"
    )
}

testSupportedMappings()
testInvalidValuesFallBackToRightOption()
testTranslationHotkeySanitization()
testDefaultTranslationKeyCode()
testKeyDownAndKeyUpTransitions()
testModifierFlagRawValueMapping()
testHoldReleaseDuringPreparationCancelsLateStart()
func testThreeHotkeysStayDistinct() {
    let dictation = HotkeyDefinition.defaultDefinition.keyCode   // 61, Right Option
    let translation = 54                                         // Right Command
    let command = 62                                             // Right Control

    expect(HotkeyDefinition.commandDisabledKeyCode == 0, "a disabled command hotkey stores zero")
    expect(HotkeyDefinition.suggestedCommandKeyCode == 62, "Right Control is the suggested command key")

    // Each role refuses a key another role already uses.
    expect(HotkeyDefinition.sanitizedCommandKeyCode(
        dictation, primaryKeyCode: dictation, translationKeyCode: translation
    ) == HotkeyDefinition.commandDisabledKeyCode, "the command key cannot be the dictation key")
    expect(HotkeyDefinition.sanitizedCommandKeyCode(
        translation, primaryKeyCode: dictation, translationKeyCode: translation
    ) == HotkeyDefinition.commandDisabledKeyCode, "the command key cannot be the translation key")
    expect(HotkeyDefinition.sanitizedCommandKeyCode(
        command, primaryKeyCode: dictation, translationKeyCode: translation
    ) == command, "a free key is accepted")
    expect(HotkeyDefinition.sanitizedCommandKeyCode(
        HotkeyDefinition.capsLockKeyCode, primaryKeyCode: dictation, translationKeyCode: translation
    ) == HotkeyDefinition.commandDisabledKeyCode, "an unsupported key is refused")

    expect(HotkeyDefinition.commandDefinition(
        forKeyCode: command, primaryKeyCode: dictation, translationKeyCode: translation
    )?.keyCode == command, "an accepted command key resolves to a definition")
    expect(HotkeyDefinition.commandDefinition(
        forKeyCode: translation, primaryKeyCode: dictation, translationKeyCode: translation
    ) == nil, "a colliding command key resolves to no definition")
    expect(HotkeyDefinition.commandDefinition(
        forKeyCode: HotkeyDefinition.commandDisabledKeyCode,
        primaryKeyCode: dictation, translationKeyCode: translation
    ) == nil, "a disabled command key resolves to no definition")

    // The automatic translation key never takes the command key.
    expect(HotkeyDefinition.defaultTranslationKeyCode(
        primaryKeyCode: dictation, commandKeyCode: 54
    ) == 62, "the suggested translation key skips the command key")
    expect(HotkeyDefinition.defaultTranslationKeyCode(primaryKeyCode: dictation) == 54,
           "with no command key the existing suggestion is unchanged")

    // The generalized helper underlying all three roles.
    expect(HotkeyDefinition.sanitizedOptionalKeyCode(62, takenKeyCodes: [61, 54]) == 62,
           "a free key passes the taken-key check")
    expect(HotkeyDefinition.sanitizedOptionalKeyCode(54, takenKeyCodes: [61, 54]) == 0,
           "a taken key is refused")
    expect(HotkeyDefinition.defaultOptionalKeyCode(
        takenKeyCodes: Set(HotkeyDefinition.supportedDefinitions.map(\.keyCode))
    ) == 0, "with every key taken there is no suggestion")
}
testThreeHotkeysStayDistinct()
print("TypelessCoreAIHotkeySupportTests passed")

/// A tap shorter than the minimum press time must start nothing at all.
func testMinimumPressThreshold() {
    var state = HoldHotkeyState()
    expect(state.armMinimumPress() == .armMinimumPress, "a key-down arms the minimum press timer")
    expect(state.armMinimumPress() == .ignore, "a duplicate key-down while arming is ignored")
    expect(state.release() == .discardShortPress, "a short tap starts nothing, so nothing is cancelled")
    expect(state.release() == .ignore, "a release with no press is ignored")

    var held = HoldHotkeyState()
    expect(held.armMinimumPress() == .armMinimumPress, "the held press also arms first")
    expect(held.minimumPressReached() == .startPreparation, "reaching the threshold permits recording")
    expect(held.minimumPressReached() == .ignore, "the threshold fires once")
    expect(held.startPreparation() == .startPreparation, "the caller then starts preparation")
    expect(held.preparationCompleted() == .beginRecording, "preparation still leads to recording")
    expect(held.release() == .stopRecording, "releasing a recording press stops it")

    var cancelled = HoldHotkeyState()
    _ = cancelled.armMinimumPress()
    _ = cancelled.minimumPressReached()
    _ = cancelled.startPreparation()
    expect(cancelled.release() == .cancelPreparation,
           "releasing during preparation still cancels the started task")

    var reset = HoldHotkeyState()
    _ = reset.armMinimumPress()
    reset.reset()
    expect(reset.armMinimumPress() == .armMinimumPress, "reset clears the arming phase")
}
testMinimumPressThreshold()

/// Two presses within the window toggle recording; slower presses do not.
func testDoubleTapDetector() {
    var detector = DoubleTapDetector(window: 0.35)
    expect(detector.press(at: 10) == .wait, "the first press waits for its pair")
    expect(detector.press(at: 10.2) == .toggle, "a press inside the window completes the pair")
    expect(detector.press(at: 10.3) == .wait,
           "a third quick press starts a new pair rather than toggling again")
    expect(detector.press(at: 10.4) == .toggle, "the fourth press completes the second pair")

    var slow = DoubleTapDetector(window: 0.35)
    expect(slow.press(at: 1) == .wait, "first press")
    expect(slow.press(at: 2) == .wait, "a press after the window does not toggle")
    expect(slow.press(at: 2.1) == .toggle, "it becomes the first press of the next pair")

    var backwards = DoubleTapDetector(window: 0.35)
    _ = backwards.press(at: 5)
    expect(backwards.press(at: 4) == .wait, "a backwards clock never produces a toggle")

    var cleared = DoubleTapDetector()
    _ = cleared.press(at: 1)
    cleared.reset()
    expect(cleared.press(at: 1.1) == .wait, "reset drops the pending first press")
}
testDoubleTapDetector()

/// Two different hotkeys must never complete one double tap between them.
func testDoubleTapIsPerKey() {
    var detector = DoubleTapDetector(window: 0.35)
    expect(detector.press(at: 10, keyCode: 61) == .wait, "the dictation key waits for its pair")
    expect(detector.press(at: 10.1, keyCode: 54) == .wait,
           "a different key does not complete the dictation pair")
    expect(detector.press(at: 10.2, keyCode: 54) == .toggle,
           "the second key completes its own pair")
    expect(detector.press(at: 10.3, keyCode: 61) == .wait, "the pair state is per key")
}
testDoubleTapIsPerKey()
