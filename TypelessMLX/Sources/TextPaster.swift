import Cocoa
import Carbon
import TypelessCoreAIWorkflowSupport

enum PasteTargetValidationMode {
    case capturedElement
    case userConfirmedTextArea
}

/// 欄位或選取資訊可能取不到（例如 LINE、Electron App）。
/// 這些欄位為選擇性：只比對實際抓到的部分，缺少的部分不阻擋貼上。
struct PasteTarget {
    let pid: pid_t
    let bundleIdentifier: String?
    let window: AXUIElement?
    let field: AXUIElement?
    let selection: CFRange?
    let validationMode: PasteTargetValidationMode
}

private struct PasteEligibilityAssessment {
    let eligibility: PasteEligibility
    let diagnostic: String?
}

class TextPaster {
    static let shared = TextPaster()
    static let lineBundleIdentifier = "jp.naver.line.mac"
    private lazy var transaction = PasteTransaction(
        pasteboard: .general,
        schedule: { delay, work in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) },
        send: { Self.postPasteEvent() },
        diagnose: { logWarn("TextPaster", "Transaction stopped: \($0)") }
    )
    private init() {}
    static var isAccessibilityGranted: Bool { AXIsProcessTrusted() }
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    static func openAccessibilitySettings() {
        if !isAccessibilityGranted {
            requestAccessibility()
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    private static func focusedField() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return focusedField(for: app)
    }
    private static func focusedField(for app: NSRunningApplication) -> AXUIElement? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let field = attribute(element, kAXFocusedUIElementAttribute),
              CFGetTypeID(field) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(field, to: AXUIElement.self)
    }
    private static func role(of field: AXUIElement?) -> String? {
        field.flatMap { attribute($0, kAXRoleAttribute) as? String }
    }
    /// The accessibility role of a captured target's field, for the context
    /// privacy decision.  Nil means the role could not be read.
    static func fieldRole(of target: PasteTarget) -> String? {
        role(of: target.field)
    }
    /// Whether the captured field is a password field.
    ///
    /// A field with no subrole is an ordinary field, so it is not treated as
    /// secure here.  A field whose role cannot be read is refused earlier, by
    /// the supported-role check in `ContextPrivacyPolicy`.
    static func fieldLooksSecure(_ target: PasteTarget) -> Bool {
        guard let field = target.field else { return true }
        guard let subrole = attribute(field, kAXSubroleAttribute) as? String else { return false }
        return subrole == (kAXSecureTextFieldSubrole as String)
    }
    /// Longest an Accessibility request may block the caller.
    static let contextMessagingTimeout: Float = 0.2
    /// Reads the text the user has selected in the captured field.
    ///
    /// Nil means the field does not report its selected text; the caller must
    /// then refuse the command rather than guess at what would be replaced.
    static func selectedText(in target: PasteTarget) -> String? {
        guard let field = target.field else { return nil }
        AXUIElementSetMessagingTimeout(field, contextMessagingTimeout)
        guard let value = attribute(field, kAXSelectedTextAttribute) as? String,
              !value.isEmpty else { return nil }
        return value
    }
    /// Reads at most `limit` characters immediately in front of the cursor.
    ///
    /// Only a bounded range is requested.  The whole field value is never
    /// fetched, so an unrelated part of the user's document is never copied
    /// into this process just to be thrown away.
    static func textBeforeCursor(in target: PasteTarget, limit: Int) -> String? {
        guard limit > 0, let field = target.field, let selection = target.selection else { return nil }
        let cursor = selection.location
        guard cursor > 0 else { return nil }
        AXUIElementSetMessagingTimeout(field, contextMessagingTimeout)
        let length = min(cursor, limit)
        var range = CFRange(location: cursor - length, length: length)
        guard let axRange = AXValueCreate(.cfRange, &range) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            field,
            kAXStringForRangeParameterizedAttribute as CFString,
            axRange,
            &value
        ) == .success, let text = value as? String else { return nil }
        // A field that answers with more than was asked for is not trusted.
        guard text.utf16.count <= length else { return nil }
        return text.isEmpty ? nil : text
    }
    static var secureInputActive: Bool {
        if IsSecureEventInputEnabled() { return true }
        guard let field = focusedField() else { return false }
        return (attribute(field, kAXSubroleAttribute) as? String) == kAXSecureTextFieldSubrole
    }
    /// 盡量抓取焦點欄位與選取範圍；抓不到時仍回傳目標，只保留程序識別。
    /// 貼上使用 CGEvent Cmd+V，不需要 AX 可寫權限，因此不檢查屬性是否可設定。
    static func captureTarget() -> PasteTarget? {
        guard isAccessibilityGranted, !secureInputActive,
              let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let field = focusedField(for: app)
        return makeTarget(app: app, field: field, validationMode: .capturedElement)
    }
    static func captureConfirmedLineTarget(expectedPID: pid_t) -> PasteTarget? {
        guard isAccessibilityGranted, !secureInputActive,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == expectedPID,
              app.bundleIdentifier == lineBundleIdentifier,
              let field = focusedField(for: app), role(of: field) == kAXTextAreaRole else { return nil }
        return makeTarget(app: app, field: field, validationMode: .userConfirmedTextArea)
    }
    private static func makeTarget(app: NSRunningApplication, field: AXUIElement?,
                                   validationMode: PasteTargetValidationMode) -> PasteTarget {
        var window: AXUIElement?
        if let field, let rawWindow = attribute(field, kAXWindowAttribute),
           CFGetTypeID(rawWindow) == AXUIElementGetTypeID() {
            window = unsafeBitCast(rawWindow, to: AXUIElement.self)
        }
        var selection: CFRange?
        if let field, let rawSelection = attribute(field, kAXSelectedTextRangeAttribute),
           CFGetTypeID(rawSelection) == AXValueGetTypeID(),
           AXValueGetType(unsafeBitCast(rawSelection, to: AXValue.self)) == .cfRange {
            var range = CFRange(location: 0, length: 0)
            if AXValueGetValue(unsafeBitCast(rawSelection, to: AXValue.self), .cfRange, &range),
               range.location >= 0, range.length >= 0 {
                selection = range
            }
        }
        return PasteTarget(pid: app.processIdentifier, bundleIdentifier: app.bundleIdentifier,
                           window: window, field: field, selection: selection,
                           validationMode: validationMode)
    }
    /// 只比對錄音開始時實際抓到的資訊。程序必須相同；視窗、欄位、選取範圍有抓到才比對。
    static func eligibility(for target: PasteTarget?) -> PasteEligibility {
        assessEligibility(for: target).eligibility
    }
    private static func assessEligibility(for target: PasteTarget?) -> PasteEligibilityAssessment {
        if secureInputActive {
            return PasteEligibilityAssessment(eligibility: .secure, diagnostic: "secure_input_active")
        }
        guard isAccessibilityGranted else {
            return PasteEligibilityAssessment(eligibility: .missingPermission,
                                              diagnostic: "accessibility_permission_missing")
        }
        guard let target else {
            return PasteEligibilityAssessment(eligibility: .targetChanged, diagnostic: "start_target_unavailable")
        }
        guard let now = captureTarget() else {
            return PasteEligibilityAssessment(eligibility: .targetChanged, diagnostic: "current_target_unavailable")
        }
        guard now.pid == target.pid else {
            if target.validationMode == .capturedElement && shouldWaitForForegroundReturn(
                capturedBundleIdentifier: target.bundleIdentifier,
                currentBundleIdentifier: now.bundleIdentifier,
                capturedFieldAvailable: target.field != nil,
                waitableBundleIdentifier: lineBundleIdentifier
            ) {
                return PasteEligibilityAssessment(eligibility: .waitForTarget, diagnostic: nil)
            }
            let startApp = target.bundleIdentifier ?? "unknown"
            let currentApp = now.bundleIdentifier ?? "unknown"
            return PasteEligibilityAssessment(eligibility: .targetChanged,
                                              diagnostic: "application_changed start_bundle=\(startApp) current_bundle=\(currentApp)")
        }
        if target.validationMode == .userConfirmedTextArea && now.bundleIdentifier != lineBundleIdentifier {
            return PasteEligibilityAssessment(eligibility: .targetChanged,
                                              diagnostic: "confirmed_line_application_changed")
        }

        var checks: [PasteTargetFact: Bool] = [:]
        if let window = target.window {
            checks[.window] = now.window.map { CFEqual($0, window) } ?? false
        }
        if let field = target.field {
            switch target.validationMode {
            case .capturedElement:
                checks[.field] = now.field.map { CFEqual($0, field) } ?? false
            case .userConfirmedTextArea:
                checks[.field] = now.field.map {
                    CFEqual($0, field) && role(of: $0) == kAXTextAreaRole
                } ?? false
            }
        }
        if let selection = target.selection {
            checks[.selection] = now.selection.map {
                $0.location == selection.location && $0.length == selection.length
            } ?? false
        }
        let mismatches = mismatchedCapturedTargetFacts(checks)
        guard !mismatches.isEmpty else {
            return PasteEligibilityAssessment(eligibility: .allowed, diagnostic: nil)
        }
        if target.validationMode == .capturedElement,
           canRequestLineTargetConfirmation(
               capturedBundleIdentifier: target.bundleIdentifier,
               currentBundleIdentifier: now.bundleIdentifier,
               sameProcess: now.pid == target.pid,
               capturedFieldAvailable: target.field != nil,
               currentFieldIsTextArea: role(of: now.field) == kAXTextAreaRole,
               mismatchedFacts: mismatches,
               lineBundleIdentifier: lineBundleIdentifier
           ) {
            return PasteEligibilityAssessment(eligibility: .needsTargetConfirmation,
                                              diagnostic: "line_field_requires_confirmation")
        }
        let captured = Self.factMask(target)
        let current = Self.factMask(now)
        return PasteEligibilityAssessment(
            eligibility: .targetChanged,
            diagnostic: "target_facts_mismatch checks=\(mismatches.map(\.rawValue).joined(separator: ",")) captured=\(captured) current=\(current) app=\(target.bundleIdentifier ?? "unknown")"
        )
    }
    private static func factMask(_ target: PasteTarget) -> String {
        PasteTargetFact.allCases.compactMap { fact in
            let isCaptured: Bool
            switch fact {
            case .window: isCaptured = target.window != nil
            case .field: isCaptured = target.field != nil
            case .selection: isCaptured = target.selection != nil
            }
            return isCaptured ? fact.rawValue : nil
        }.joined(separator: ",")
    }
    func pasteText(_ text: String, target: PasteTarget?, isCurrent: @escaping () -> Bool,
                   onWaitingForTarget: @escaping () -> Bool = { false },
                   onNeedsTargetConfirmation: @escaping () -> Bool = { false },
                   completion: @escaping (DeliveryResult) -> Void) {
        transaction.enqueue(text, eligibility: {
            let assessment = Self.assessEligibility(for: target)
            if let diagnostic = assessment.diagnostic {
                logWarn("TextPaster", "Eligibility blocked: \(diagnostic)")
            }
            return assessment.eligibility
        }, isCurrent: isCurrent, onWaitingForTarget: onWaitingForTarget,
        onNeedsTargetConfirmation: onNeedsTargetConfirmation) { result in
            logInfo("TextPaster", "Delivery: \(result.rawValue), chars=\(text.count)")
            completion(result)
        }
    }
    /// 手動複製仍檢查安全欄位。不自動重試貼上。
    @discardableResult func copyText(_ text: String) -> Bool {
        guard !Self.secureInputActive else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }
    private static func postPasteEvent() -> Bool {
        guard isAccessibilityGranted, !secureInputActive,
              let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return false }
        down.flags = .maskCommand; up.flags = .maskCommand
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        return true
    }
}
