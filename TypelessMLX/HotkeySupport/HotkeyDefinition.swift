import Foundation

/// The four modifier families that can be used as a dictation hotkey.
///
/// This type deliberately does not depend on AppKit.  NSEvent flags are
/// converted to `HotkeyModifierState` at the app boundary so the mapping and
/// transition logic can be exercised by a small offline executable test.
public enum HotkeyModifier: String, CaseIterable, Sendable {
    case option
    case command
    case control
    case shift

    public var symbol: String {
        switch self {
        case .option: return "⌥"
        case .command: return "⌘"
        case .control: return "⌃"
        case .shift: return "⇧"
        }
    }

    public var displayName: String {
        switch self {
        case .option: return "Option"
        case .command: return "Command"
        case .control: return "Control"
        case .shift: return "Shift"
        }
    }
}

/// Which side of the keyboard the modifier belongs to.
public enum HotkeySide: String, CaseIterable, Sendable {
    case left
    case right

    public var displayName: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

/// The modifier state needed by the hotkey state machine.
///
/// It is intentionally a value type with explicit booleans rather than an
/// AppKit `NSEvent.ModifierFlags` wrapper.  This keeps all key-code and
/// key-down/key-up rules platform-neutral and easy to test.
public struct HotkeyModifierState: Equatable, Sendable {
    // NSEvent.ModifierFlags uses these device-independent bit positions. Keep
    // the platform raw-value knowledge here so event consumers do not each
    // maintain their own modifier-to-flag mapping.
    public static let shiftFlagRawValue: UInt = 1 << 17
    public static let controlFlagRawValue: UInt = 1 << 18
    public static let optionFlagRawValue: UInt = 1 << 19
    public static let commandFlagRawValue: UInt = 1 << 20

    public let option: Bool
    public let command: Bool
    public let control: Bool
    public let shift: Bool

    public init(
        option: Bool = false,
        command: Bool = false,
        control: Bool = false,
        shift: Bool = false
    ) {
        self.option = option
        self.command = command
        self.control = control
        self.shift = shift
    }

    public init(eventModifierFlagsRawValue rawValue: UInt) {
        self.init(
            option: rawValue & Self.optionFlagRawValue != 0,
            command: rawValue & Self.commandFlagRawValue != 0,
            control: rawValue & Self.controlFlagRawValue != 0,
            shift: rawValue & Self.shiftFlagRawValue != 0
        )
    }

    public func contains(_ modifier: HotkeyModifier) -> Bool {
        switch modifier {
        case .option: return option
        case .command: return command
        case .control: return control
        case .shift: return shift
        }
    }
}

public enum HotkeyTransition: Equatable, Sendable {
    case keyDown
    case keyUp
}

/// A supported single-modifier dictation hotkey.
public struct HotkeyDefinition: Equatable, Sendable {
    public let keyCode: Int
    public let modifier: HotkeyModifier
    public let side: HotkeySide

    public init(keyCode: Int, modifier: HotkeyModifier, side: HotkeySide) {
        self.keyCode = keyCode
        self.modifier = modifier
        self.side = side
    }

    public var displayName: String {
        "\(side.displayName) \(modifier.symbol) \(modifier.displayName)"
    }

    /// Existing installations use Right Option (virtual key code 61).
    public static let defaultDefinition = HotkeyDefinition(
        keyCode: 61,
        modifier: .option,
        side: .right
    )

    public static let escapeKeyCode = 53
    public static let capsLockKeyCode = 57

    /// Supported macOS virtual key-code mappings.  The list is kept in one
    /// place so the settings UI and event monitor cannot drift apart.
    public static let supportedDefinitions: [HotkeyDefinition] = [
        HotkeyDefinition(keyCode: 58, modifier: .option, side: .left),
        HotkeyDefinition(keyCode: 61, modifier: .option, side: .right),
        HotkeyDefinition(keyCode: 55, modifier: .command, side: .left),
        HotkeyDefinition(keyCode: 54, modifier: .command, side: .right),
        HotkeyDefinition(keyCode: 59, modifier: .control, side: .left),
        HotkeyDefinition(keyCode: 62, modifier: .control, side: .right),
        HotkeyDefinition(keyCode: 56, modifier: .shift, side: .left),
        HotkeyDefinition(keyCode: 60, modifier: .shift, side: .right)
    ]

    public static func definition(forKeyCode keyCode: Int) -> HotkeyDefinition? {
        supportedDefinitions.first { $0.keyCode == keyCode }
    }

    /// Returns a valid definition for persisted or user-provided input.
    /// Invalid values always fall back to the historical Right Option default.
    public static func sanitizedDefinition(forKeyCode keyCode: Int) -> HotkeyDefinition {
        definition(forKeyCode: keyCode) ?? defaultDefinition
    }

    public static func sanitizedKeyCode(_ keyCode: Int) -> Int {
        sanitizedDefinition(forKeyCode: keyCode).keyCode
    }

    public static func isSupportedKeyCode(_ keyCode: Int) -> Bool {
        definition(forKeyCode: keyCode) != nil
    }

    /// Stored when no second hotkey is assigned.  Zero is never a supported
    /// modifier key code, so it cannot collide with a real assignment.
    public static let translationDisabledKeyCode = 0

    /// Stored when no command hotkey is assigned.
    public static let commandDisabledKeyCode = 0

    /// Suggested command hotkey: Right Control.  It stays disabled until the
    /// user assigns it, so it cannot collide with another app by default.
    public static let suggestedCommandKeyCode = 62

    /// An optional second or third hotkey must stay distinct from every key
    /// already in use, otherwise one physical press would mean two things.
    public static func sanitizedOptionalKeyCode(_ keyCode: Int, takenKeyCodes: Set<Int>) -> Int {
        guard isSupportedKeyCode(keyCode), !takenKeyCodes.contains(keyCode) else {
            return translationDisabledKeyCode
        }
        return keyCode
    }

    /// First free key in the preference order, or the disabled value.
    public static func defaultOptionalKeyCode(
        takenKeyCodes: Set<Int>,
        preferenceOrder: [Int] = translationPreferenceOrder
    ) -> Int {
        for candidate in preferenceOrder where !takenKeyCodes.contains(candidate) {
            if isSupportedKeyCode(candidate) { return candidate }
        }
        return translationDisabledKeyCode
    }

    public static func optionalDefinition(
        forKeyCode keyCode: Int,
        takenKeyCodes: Set<Int>
    ) -> HotkeyDefinition? {
        let sanitized = sanitizedOptionalKeyCode(keyCode, takenKeyCodes: takenKeyCodes)
        guard sanitized != translationDisabledKeyCode else { return nil }
        return definition(forKeyCode: sanitized)
    }

    /// The translation hotkey is optional and must stay distinct from the
    /// dictation hotkey, otherwise one physical press would mean two things.
    public static func sanitizedTranslationKeyCode(_ keyCode: Int, primaryKeyCode: Int) -> Int {
        sanitizedOptionalKeyCode(keyCode, takenKeyCodes: [primaryKeyCode])
    }

    /// The command hotkey must differ from both the dictation and the
    /// translation hotkey.
    public static func sanitizedCommandKeyCode(
        _ keyCode: Int,
        primaryKeyCode: Int,
        translationKeyCode: Int
    ) -> Int {
        sanitizedOptionalKeyCode(keyCode, takenKeyCodes: [primaryKeyCode, translationKeyCode])
    }

    public static func commandDefinition(
        forKeyCode keyCode: Int,
        primaryKeyCode: Int,
        translationKeyCode: Int
    ) -> HotkeyDefinition? {
        optionalDefinition(
            forKeyCode: keyCode,
            takenKeyCodes: [primaryKeyCode, translationKeyCode]
        )
    }

    /// Preference order for an automatically assigned translation hotkey.
    /// Right-hand modifiers come first: they are the easiest to reach next to
    /// the default Right Option dictation key.
    public static let translationPreferenceOrder = [54, 61, 62, 60, 55, 58, 59, 56]

    /// Suggests a translation hotkey when the user picks a target language and
    /// has none assigned.  Never returns the dictation key.
    public static func defaultTranslationKeyCode(primaryKeyCode: Int, commandKeyCode: Int = 0) -> Int {
        defaultOptionalKeyCode(takenKeyCodes: [primaryKeyCode, commandKeyCode])
    }

    /// Returns the second hotkey's definition, or `nil` when it is disabled or
    /// conflicts with the dictation hotkey.
    public static func translationDefinition(forKeyCode keyCode: Int, primaryKeyCode: Int) -> HotkeyDefinition? {
        let sanitized = sanitizedTranslationKeyCode(keyCode, primaryKeyCode: primaryKeyCode)
        guard sanitized != translationDisabledKeyCode else { return nil }
        return definition(forKeyCode: sanitized)
    }

    public static func unsupportedKeyMessage(forKeyCode keyCode: Int) -> String {
        if keyCode == capsLockKeyCode {
            return "不支援 Caps Lock，請選擇 Option、Command、Control 或 Shift"
        }
        return "不支援此按鍵，請選擇 Option、Command、Control 或 Shift"
    }

    /// Whether a flagsChanged event represents the selected modifier being
    /// pressed.  The caller must already have matched the event key code.
    public func isKeyDown(for state: HotkeyModifierState) -> Bool {
        state.contains(modifier)
    }

    public func transition(for state: HotkeyModifierState) -> HotkeyTransition {
        isKeyDown(for: state) ? .keyDown : .keyUp
    }

    public func matches(keyCode: Int, state: HotkeyModifierState) -> Bool {
        keyCode == self.keyCode && isKeyDown(for: state)
    }
}
