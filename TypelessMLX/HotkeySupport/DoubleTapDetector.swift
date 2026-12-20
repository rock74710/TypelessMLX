/// What a key-down means in double-tap mode.
public enum DoubleTapAction: Equatable, Sendable {
    /// The second press of a pair arrived in time.
    case toggle
    /// A first press, or a press too late to pair with the previous one.
    case wait
}

/// Recognizes two presses of the same hotkey in quick succession.
///
/// Only key-down events are fed in.  The detector keeps a single timestamp,
/// so a long stream of slow presses never accumulates state.
public struct DoubleTapDetector: Sendable {
    /// Longest gap between the two presses of one double tap.
    public let window: Double
    private var previousPress: Double?
    /// Which key produced the pending first press.  Two different hotkeys must
    /// never complete one pair between them.
    private var previousKeyCode: Int?

    public init(window: Double = 0.35) {
        self.window = max(0, window)
    }

    /// Reports what this key-down means, at the given monotonic time.
    public mutating func press(at time: Double, keyCode: Int = 0) -> DoubleTapAction {
        guard let previous = previousPress, previousKeyCode == keyCode else {
            previousPress = time
            previousKeyCode = keyCode
            return .wait
        }
        // A press before the previous one means the clock moved backwards;
        // treat it as a fresh first press rather than a pair.
        guard time >= previous, time - previous <= window else {
            previousPress = time
            return .wait
        }
        previousPress = nil
        previousKeyCode = nil
        return .toggle
    }

    public mutating func reset() {
        previousPress = nil
        previousKeyCode = nil
    }
}
