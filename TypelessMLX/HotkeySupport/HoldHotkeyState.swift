/// Actions for a hold-to-talk hotkey while audio setup runs asynchronously.
public enum HoldHotkeyAction: Equatable, Sendable {
    /// The key went down.  Wait for the minimum press time before anything
    /// observable happens.
    case armMinimumPress
    case startPreparation
    case beginRecording
    case stopRecording
    case cancelPreparation
    /// The key was released before the minimum press time.  Nothing was
    /// started, so there is nothing to cancel.
    case discardShortPress
    case ignore
}

/// Tracks one hold-to-talk press across asynchronous recording preparation.
public struct HoldHotkeyState: Sendable {
    private enum Phase: Sendable {
        case idle
        /// Key is down, but has not been held long enough to record.
        case arming
        case preparing
        case recording
    }

    private var phase: Phase = .idle

    public init() {}

    /// The key went down.  No audio or indicator may start yet.
    public mutating func armMinimumPress() -> HoldHotkeyAction {
        guard case .idle = phase else { return .ignore }
        phase = .arming
        return .armMinimumPress
    }

    /// The key has now been held for the minimum press time.  The caller may
    /// start the recording, which begins with `startPreparation()`.
    public mutating func minimumPressReached() -> HoldHotkeyAction {
        guard case .arming = phase else { return .ignore }
        phase = .idle
        return .startPreparation
    }

    public mutating func startPreparation() -> HoldHotkeyAction {
        guard case .idle = phase else { return .ignore }
        phase = .preparing
        return .startPreparation
    }

    public mutating func preparationCompleted() -> HoldHotkeyAction {
        guard case .preparing = phase else { return .ignore }
        phase = .recording
        return .beginRecording
    }

    public mutating func release() -> HoldHotkeyAction {
        switch phase {
        case .idle:
            return .ignore
        case .arming:
            phase = .idle
            return .discardShortPress
        case .preparing:
            phase = .idle
            return .cancelPreparation
        case .recording:
            phase = .idle
            return .stopRecording
        }
    }

    public mutating func reset() {
        phase = .idle
    }
}
