import Cocoa
import Carbon
import TypelessCoreAIWorkflowSupport

/// 欄位或選取資訊可能取不到（例如 LINE、Electron App）。
/// 這些欄位為選擇性：只比對實際抓到的部分，缺少的部分不阻擋貼上。
struct PasteTarget {
    let pid: pid_t
    let window: AXUIElement?
    let field: AXUIElement?
    let selection: CFRange?
}

class TextPaster {
    static let shared = TextPaster()
    private lazy var transaction = PasteTransaction(
        pasteboard: .general,
        schedule: { delay, work in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) },
        send: { Self.postPasteEvent() }
    )
    private init() {}
    static var isAccessibilityGranted: Bool { AXIsProcessTrusted() }
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    static func openAccessibilitySettings() {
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
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let field = attribute(element, kAXFocusedUIElementAttribute),
              CFGetTypeID(field) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(field, to: AXUIElement.self)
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
        let field = focusedField()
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
        return PasteTarget(pid: app.processIdentifier, window: window, field: field, selection: selection)
    }
    /// 只比對錄音開始時實際抓到的資訊。程序必須相同；視窗、欄位、選取範圍有抓到才比對。
    static func eligibility(for target: PasteTarget?) -> PasteEligibility {
        if secureInputActive { return .secure }
        guard isAccessibilityGranted else { return .missingPermission }
        guard let target, let now = captureTarget(), now.pid == target.pid else { return .targetChanged }
        let comparisons: [Bool?] = [
            target.window.map { window in now.window.map { CFEqual($0, window) } ?? false },
            target.field.map { field in now.field.map { CFEqual($0, field) } ?? false },
            target.selection.map { selection in
                now.selection.map { $0.location == selection.location && $0.length == selection.length } ?? false
            }
        ]
        return capturedFactsAgree(comparisons) ? .allowed : .targetChanged
    }
    func pasteText(_ text: String, target: PasteTarget?, isCurrent: @escaping () -> Bool,
                   completion: @escaping (DeliveryResult) -> Void) {
        transaction.enqueue(text, eligibility: { Self.eligibility(for: target) }, isCurrent: isCurrent) { result in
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
