import Cocoa
import TypelessCoreAIWorkflowSupport

func check(_ value: @autoclosure () -> Bool, _ message: String) {
    if !value() { fatalError(message) }
}
final class WaitingPasteFixture {
    let board = NSPasteboard.withUniqueName()
    let waitDuration: TimeInterval
    var scheduled: [(TimeInterval, () -> Void)] = []
    var eligibility: PasteEligibility = .waitForTarget
    var current = true
    var now = 100.0
    var sent = 0
    var waitNotifications = 0
    var confirmationNotifications = 0
    var confirmationPromptAvailable = true
    var results: [DeliveryResult] = []
    var diagnostics: [String] = []
    lazy var paster = PasteTransaction(
        pasteboard: board,
        schedule: { [unowned self] delay, work in scheduled.append((delay, work)) },
        send: { [unowned self] in sent += 1; return true },
        diagnose: { [unowned self] in diagnostics.append($0) },
        monotonicTime: { [unowned self] in now },
        targetWaitDuration: waitDuration,
        targetPollInterval: 0.25
    )

    init(waitDuration: TimeInterval = 30) { self.waitDuration = waitDuration }
    deinit { board.releaseGlobally() }

    func enqueue(_ text: String) {
        paster.enqueue(text, eligibility: { [unowned self] in eligibility },
                       isCurrent: { [unowned self] in current },
                       onWaitingForTarget: { [unowned self] in waitNotifications += 1; return true },
                       onNeedsTargetConfirmation: { [unowned self] in
                           confirmationNotifications += 1
                           return confirmationPromptAvailable
                       }) {
            [unowned self] in results.append($0)
        }
    }

    func advance(extraDelay: TimeInterval = 0) {
        check(!scheduled.isEmpty, "missing waiting paste step")
        let (delay, work) = scheduled.removeFirst()
        now += delay + extraDelay
        work()
    }
}
let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
var scheduled: [() -> Void] = []
var sent = 0
var eventSucceeds = true
var results: [DeliveryResult] = []
var eligibility = PasteEligibility.allowed
var current = true
let paster = PasteTransaction(pasteboard: board, schedule: { _, work in scheduled.append(work) }, send: { sent += 1; return eventSucceeds })
func enqueue(_ text: String) {
    paster.enqueue(text, eligibility: { eligibility }, isCurrent: { current }) { results.append($0) }
}
func advance() { check(!scheduled.isEmpty, "missing scheduled step"); scheduled.removeFirst()() }
board.setString("original", forType: .string)
enqueue("dictation")
advance()
check(sent == 1 && results == [.sent], "event result")
board.clearContents(); board.setString("new copy", forType: .string)
advance()
check(board.string(forType: .string) == "new copy", "must preserve new copy")
board.clearContents()
enqueue("first"); enqueue("second")
advance(); advance()
check(board.string(forType: .string) == "second", "second begins after first restores")
advance(); advance()
check(board.pasteboardItems?.isEmpty != false, "restore empty clipboard")
eligibility = .targetChanged
enqueue("blocked")
check(results.last == .retained && scheduled.isEmpty, "target change must retain text without write")
eligibility = .secure
enqueue("secret")
check(results.last == .blocked && scheduled.isEmpty, "secure must block")
eligibility = .allowed
enqueue("cancel")
current = false
advance()
check(results.last == .cancelled, "cancel before event")
check(board.pasteboardItems?.isEmpty != false, "cancel restores clipboard")
current = true
enqueue("changed focus")
eligibility = .targetChanged
advance()
check(results.last == .retained, "recheck focus before event")
eligibility = .allowed
enqueue("foreground changed after staging")
eligibility = .waitForTarget
advance()
check(results.last == .retained && scheduled.isEmpty, "no foreground wait after clipboard staging")
check(board.pasteboardItems?.isEmpty != false, "post-stage target change restores clipboard")
eligibility = .allowed
enqueue("clipboard race")
board.clearContents(); board.setString("user copy before event", forType: .string)
advance()
check(board.string(forType: .string) == "user copy before event", "must not overwrite intervening copy")
check(sent == 3, "no events after cancel or focus change")
eligibility = .missingPermission
enqueue("no permission")
check(results.last == .failed && scheduled.isEmpty, "missing permission")
eligibility = .allowed
enqueue("secure during delay")
eligibility = .secure
advance()
check(results.last == .blocked, "secure check immediately before event")
check(board.string(forType: .string) == "user copy before event", "secure cancels temporary copy")
eligibility = .allowed
eventSucceeds = false
enqueue("event failed")
advance()
check(results.last == .failed, "send failure")
check(board.string(forType: .string) == "user copy before event", "failed send restores owned clipboard")
// 使用自有文字編輯器與獨立剪貼簿，不送出系統按鍵。
let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
editor.string = "before after"
editor.setSelectedRange(NSRange(location: 7, length: 0))
let editorRange = editor.selectedRange()
var editorOutcome: DeliveryResult?
let editorPaster = PasteTransaction(pasteboard: board,
    schedule: { _, work in scheduled.append(work) },
    send: {
        guard let text = board.string(forType: .string) else { return false }
        editor.insertText(text, replacementRange: editor.selectedRange())
        return true
    })
let editorEligibility: () -> PasteEligibility = { editor.selectedRange() == editorRange ? .allowed : .targetChanged }
editorPaster.enqueue("typed ", eligibility: editorEligibility, isCurrent: { true }) { editorOutcome = $0 }
advance()
check(editor.string == "before typed after" && editorOutcome == .sent, "owned editor receives text at captured range")
advance()
editor.setSelectedRange(editorRange)
editorPaster.enqueue("wrong ", eligibility: editorEligibility, isCurrent: { true }) { editorOutcome = $0 }
editor.setSelectedRange(NSRange(location: 0, length: 0))
advance()
check(editor.string == "before typed after" && editorOutcome == .retained, "changed editor selection blocks event")
let lifecycle = DictationLifecycle()
let a = lifecycle.begin()
check(lifecycle.isCurrent(a), "new task")
check(lifecycle.finish(a, phase: .cancelled), "cancel")
let b = lifecycle.begin()
check(!lifecycle.finish(a, phase: .completed), "late result")
check(lifecycle.isCurrent(b), "new task unaffected")
check(lifecycle.finish(b, phase: .completed), "complete once")
check(!lifecycle.finish(b, phase: .failed), "duplicate completion")
let oldJSON = """
[{"id":"00000000-0000-0000-0000-000000000001","text":"old","timestamp":0,"duration":1,"model":"macos-speech"}]
"""
let entries = try JSONDecoder().decode([TranscriptionRecord].self, from: Data(oldJSON.utf8))
check(entries[0].originalText == "old" && entries[0].delivery == .retained, "legacy defaults")
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: root) }
let store = try RecoveryStore(directory: root, maxAge: 10, maxCount: 2, maxBytes: 20)
func audio(_ name: String, count: Int) throws -> URL {
    let p = root.deletingLastPathComponent().appendingPathComponent("test-\(UUID())-\(name)")
    try Data(repeating: 1, count: count).write(to: p)
    return p
}
let u1 = try audio("one", count: 8)
let r1 = try store.retain(u1, now: Date(timeIntervalSince1970: 100))
check(!FileManager.default.fileExists(atPath: u1.path), "retention removes temp")
let u2 = try audio("two", count: 8)
_ = try store.retain(u2, now: Date(timeIntervalSince1970: 101))
let u3 = try audio("three", count: 8)
_ = try store.retain(u3, now: Date(timeIntervalSince1970: 102))
check(store.url(for: r1) == nil, "count and size prune oldest")
let reopened = try RecoveryStore(directory: root, maxAge: 10, maxCount: 2, maxBytes: 20, now: Date(timeIntervalSince1970: 103))
check(reopened.identifiers.count == 2, "restart keeps valid data")
try reopened.cleanup(now: Date(timeIntervalSince1970: 200))
check(reopened.identifiers.isEmpty, "expiry after restart")
check(reopened.url(for: "../../outside.wav") == nil, "path confinement")
let attrs = try FileManager.default.attributesOfItem(atPath: root.path)
check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700, "private directory")
let limit = try RecoveryStore(directory: root, maxAge: 10, maxCount: 10, maxBytes: 10, now: Date(timeIntervalSince1970: 200))
let p1 = try audio("size1", count: 8)
let first = try limit.retain(p1, now: Date(timeIntervalSince1970: 200))
let p2 = try audio("size2", count: 8)
let second = try limit.retain(p2, now: Date(timeIntervalSince1970: 201))
check(limit.url(for: first) == nil && limit.url(for: second) != nil, "byte limit removes oldest")
let fileAttrs = try FileManager.default.attributesOfItem(atPath: limit.url(for: second)!.path)
check((fileAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "private recording")
try limit.clear()
check(limit.identifiers.isEmpty, "clear all recovery recordings")
// 目標比對：沒抓到的資訊不阻擋貼上；不符項目要能診斷。
check(mismatchedCapturedTargetFacts([:]).isEmpty, "uncaptured facts allow paste")
check(mismatchedCapturedTargetFacts([.window: true, .field: true]).isEmpty,
      "captured and matching facts allow paste")
check(mismatchedCapturedTargetFacts([.window: true, .field: false]) == [.field],
      "changed field is identified")
check(mismatchedCapturedTargetFacts([.selection: false]) == [.selection],
      "vanished selection is identified")

let lineBundle = "jp.naver.line.mac"
let terminalBundle = "com.apple.Terminal"
check(shouldWaitForForegroundReturn(capturedBundleIdentifier: lineBundle,
                                    currentBundleIdentifier: terminalBundle,
                                    capturedFieldAvailable: true,
                                    waitableBundleIdentifier: lineBundle),
      "LINE with a captured field can wait for foreground return")
check(!shouldWaitForForegroundReturn(capturedBundleIdentifier: "com.apple.TextEdit",
                                     currentBundleIdentifier: terminalBundle,
                                     capturedFieldAvailable: true,
                                     waitableBundleIdentifier: lineBundle),
      "other apps do not wait")
check(!shouldWaitForForegroundReturn(capturedBundleIdentifier: lineBundle,
                                     currentBundleIdentifier: terminalBundle,
                                     capturedFieldAvailable: false,
                                     waitableBundleIdentifier: lineBundle),
      "LINE without a captured field does not wait")
check(!shouldWaitForForegroundReturn(capturedBundleIdentifier: lineBundle,
                                     currentBundleIdentifier: lineBundle,
                                     capturedFieldAvailable: true,
                                     waitableBundleIdentifier: lineBundle),
      "same foreground app does not wait")
check(canRequestLineTargetConfirmation(capturedBundleIdentifier: lineBundle,
                                      currentBundleIdentifier: lineBundle,
                                      sameProcess: true,
                                      capturedFieldAvailable: true,
                                      currentFieldIsTextArea: true,
                                      mismatchedFacts: [.field],
                                      lineBundleIdentifier: lineBundle),
      "field-only LINE mismatch can request explicit confirmation")
check(!canRequestLineTargetConfirmation(capturedBundleIdentifier: lineBundle,
                                       currentBundleIdentifier: lineBundle,
                                       sameProcess: true,
                                       capturedFieldAvailable: true,
                                       currentFieldIsTextArea: false,
                                       mismatchedFacts: [.field],
                                       lineBundleIdentifier: lineBundle),
      "non-text-area LINE target cannot request confirmation")
check(!canRequestLineTargetConfirmation(capturedBundleIdentifier: lineBundle,
                                       currentBundleIdentifier: lineBundle,
                                       sameProcess: true,
                                       capturedFieldAvailable: true,
                                       currentFieldIsTextArea: true,
                                       mismatchedFacts: [.field, .selection],
                                       lineBundleIdentifier: lineBundle),
      "selection mismatch blocks confirmation")
check(!canRequestLineTargetConfirmation(capturedBundleIdentifier: lineBundle,
                                       currentBundleIdentifier: lineBundle,
                                       sameProcess: false,
                                       capturedFieldAvailable: true,
                                       currentFieldIsTextArea: true,
                                       mismatchedFacts: [.field],
                                       lineBundleIdentifier: lineBundle),
      "different process blocks confirmation")

let resumeWait = WaitingPasteFixture()
resumeWait.board.setString("original clipboard", forType: .string)
resumeWait.enqueue("dictation")
check(resumeWait.results.isEmpty && resumeWait.sent == 0 &&
      resumeWait.board.string(forType: .string) == "original clipboard" &&
      resumeWait.waitNotifications == 1,
      "waiting leaves clipboard untouched")
resumeWait.advance()
check(resumeWait.results.isEmpty && resumeWait.waitNotifications == 1 &&
      resumeWait.board.string(forType: .string) == "original clipboard",
      "waiting prompt is sent only once")
resumeWait.eligibility = .allowed
resumeWait.advance()
check(resumeWait.board.string(forType: .string) == "dictation" && resumeWait.sent == 0,
      "clipboard stages only after target returns")
resumeWait.advance()
check(resumeWait.results.last == .sent && resumeWait.sent == 1,
      "returned target receives one paste event")
resumeWait.advance()
check(resumeWait.board.string(forType: .string) == "original clipboard",
      "successful waiting paste restores clipboard")

let timeoutWait = WaitingPasteFixture(waitDuration: 1)
timeoutWait.board.setString("original clipboard", forType: .string)
timeoutWait.enqueue("timeout")
for _ in 0..<4 { timeoutWait.advance() }
check(timeoutWait.results.last == .retained && timeoutWait.sent == 0,
      "short test timeout retains without pasting")
check(timeoutWait.board.string(forType: .string) == "original clipboard" &&
      timeoutWait.diagnostics.contains("target_return_wait_timed_out"),
      "timeout leaves clipboard untouched and is diagnosed")

let lineConfirmation = WaitingPasteFixture()
lineConfirmation.board.setString("original clipboard", forType: .string)
lineConfirmation.eligibility = .needsTargetConfirmation
lineConfirmation.enqueue("pending result")
check(lineConfirmation.results.last == .retained && lineConfirmation.sent == 0 &&
      lineConfirmation.board.string(forType: .string) == "original clipboard" &&
      lineConfirmation.confirmationNotifications == 1 && lineConfirmation.scheduled.isEmpty,
      "explicit confirmation keeps result without staging clipboard")

let hiddenConfirmation = WaitingPasteFixture()
hiddenConfirmation.board.setString("original clipboard", forType: .string)
hiddenConfirmation.eligibility = .needsTargetConfirmation
hiddenConfirmation.confirmationPromptAvailable = false
hiddenConfirmation.enqueue("unprompted result")
check(hiddenConfirmation.results.last == .retained && hiddenConfirmation.sent == 0 &&
      hiddenConfirmation.board.string(forType: .string) == "original clipboard" &&
      hiddenConfirmation.confirmationNotifications == 1 &&
      hiddenConfirmation.diagnostics.contains("line_target_confirmation_unavailable"),
      "confirmation without a visible prompt fails closed")

let thirtySecondWait = WaitingPasteFixture()
thirtySecondWait.enqueue("thirty second wait")
for _ in 0..<119 { thirtySecondWait.advance() }
check(thirtySecondWait.results.isEmpty && thirtySecondWait.waitNotifications == 1,
      "30 second wait remains open until its deadline")
thirtySecondWait.advance()
check(thirtySecondWait.results.last == .retained && thirtySecondWait.sent == 0,
      "30 second deadline retains without pasting")

let lateReturn = WaitingPasteFixture(waitDuration: 1)
lateReturn.board.setString("original clipboard", forType: .string)
lateReturn.enqueue("late return")
lateReturn.eligibility = .allowed
lateReturn.advance(extraDelay: 1)
check(lateReturn.results.last == .retained && lateReturn.sent == 0,
      "callback after deadline cannot paste")
check(lateReturn.board.string(forType: .string) == "original clipboard" &&
      lateReturn.diagnostics.contains("target_return_wait_timed_out"),
      "late return leaves clipboard untouched")

let lateConfirmation = WaitingPasteFixture(waitDuration: 1)
lateConfirmation.enqueue("late confirmation")
lateConfirmation.eligibility = .needsTargetConfirmation
lateConfirmation.advance(extraDelay: 0.75)
check(lateConfirmation.results.last == .retained && lateConfirmation.sent == 0 &&
      lateConfirmation.confirmationNotifications == 0,
      "target confirmation at deadline does not reopen pending state")

let cancelledWait = WaitingPasteFixture()
cancelledWait.board.setString("original clipboard", forType: .string)
cancelledWait.enqueue("cancelled wait")
cancelledWait.current = false
cancelledWait.advance()
check(cancelledWait.results.last == .cancelled && cancelledWait.sent == 0 &&
      cancelledWait.board.string(forType: .string) == "original clipboard",
      "stale task cancels before clipboard staging")

let secureWait = WaitingPasteFixture()
secureWait.board.setString("original clipboard", forType: .string)
secureWait.enqueue("secure wait")
secureWait.eligibility = .secure
secureWait.advance()
check(secureWait.results.last == .blocked && secureWait.sent == 0 &&
      secureWait.board.string(forType: .string) == "original clipboard",
      "secure input blocks while waiting")

let permissionWait = WaitingPasteFixture()
permissionWait.board.setString("original clipboard", forType: .string)
permissionWait.enqueue("permission wait")
permissionWait.eligibility = .missingPermission
permissionWait.advance()
check(permissionWait.results.last == .failed && permissionWait.sent == 0 &&
      permissionWait.board.string(forType: .string) == "original clipboard",
      "permission loss fails while waiting")

let mismatchedReturn = WaitingPasteFixture()
mismatchedReturn.board.setString("original clipboard", forType: .string)
mismatchedReturn.enqueue("changed field")
mismatchedReturn.eligibility = .targetChanged
mismatchedReturn.advance()
check(mismatchedReturn.results.last == .retained && mismatchedReturn.sent == 0 &&
      mismatchedReturn.board.string(forType: .string) == "original clipboard",
      "changed captured target fails closed")

var confirmationTicket = PendingTargetConfirmation(processID: 42, startedAt: 10, lifetime: 30)
check(!confirmationTicket.consume(at: 11, currentProcessID: 43, targetIsValid: true),
      "confirmation ticket rejects another process")
check(confirmationTicket.consume(at: 11, currentProcessID: 42, targetIsValid: true),
      "confirmation ticket accepts original process once")
check(!confirmationTicket.consume(at: 12, currentProcessID: 42, targetIsValid: true),
      "confirmation ticket is one shot")
var expiredTicket = PendingTargetConfirmation(processID: 42, startedAt: 10, lifetime: 30)
check(expiredTicket.isExpired(at: 40) &&
      !expiredTicket.consume(at: 40, currentProcessID: 42, targetIsValid: true),
      "confirmation ticket expires at 30 seconds")
var cancelledTicket = PendingTargetConfirmation(processID: 42, startedAt: 10, lifetime: 30)
cancelledTicket.cancel()
check(cancelledTicket.isExpired(at: 11) &&
      !cancelledTicket.consume(at: 11, currentProcessID: 42, targetIsValid: true),
      "cancelled confirmation ticket cannot be used")

func testCommandRecordKeepsTheOriginalSelection() throws {
    let selection = "我們下午三點開會"
    let record = TranscriptionRecord(
        text: "下午三點開會",
        duration: 2,
        model: "macos",
        originalText: selection,
        isCommand: true
    )
    check(record.isCommand, "a command rewrite must be marked")
    check(record.originalText == selection, "the selected text must be recoverable")

    let data = try JSONEncoder().encode([record])
    let reloaded = try JSONDecoder().decode([TranscriptionRecord].self, from: data)
    check(reloaded.first?.isCommand == true, "the mark must survive a save and load")
    check(reloaded.first?.originalText == selection, "the original must survive a save and load")

    // History written before this feature has no isCommand field.
    let legacy = """
    [{"id":"\(UUID().uuidString)","text":"舊紀錄","timestamp":0,"duration":1,"model":"macos"}]
    """
    let old = try JSONDecoder().decode([TranscriptionRecord].self, from: Data(legacy.utf8))
    check(old.first?.isCommand == false, "older history must decode as ordinary dictation")
    check(old.first?.originalText == "舊紀錄", "older history keeps its text")
}
try testCommandRecordKeepsTheOriginalSelection()


func testUsageStatisticsCountOnly() throws {
    var stats = UsageStatistics()
    stats.recordDictation(day: "2026-12-20", characters: 10)
    stats.recordDictation(day: "2026-12-20", characters: 5)
    stats.recordDictation(day: "2026-12-20", characters: 0)
    check(stats.days.count == 1, "one day must stay one entry")
    check(stats.days[0].dictations == 3, "three dictations are counted")
    check(stats.days[0].characters == 15, "characters add up")
    stats.recordShortPress(day: "2026-12-20")
    check(stats.days[0].shortPresses == 1, "short presses are counted separately")
    check(stats.days[0].dictations == 3, "a short press is not a dictation")

    // Out-of-order days still produce an ordered list.
    stats.recordDictation(day: "2026-12-18", characters: 2)
    check(stats.days.map(\.day) == ["2026-12-18", "2026-12-20"], "days stay in order")

    let trimmed = stats.trimmed(keepingDaysFrom: "2026-12-20")
    check(trimmed.days.map(\.day) == ["2026-12-20"], "trimming keeps the boundary day")

    let totals = stats.total(from: "2026-12-19", to: "2026-12-21")
    check(totals.dictations == 3 && totals.characters == 15,
          "totals cover only the requested range")

    let grid = stats.grid(calendarDays: ["2026-12-18", "2026-12-19", "2026-12-20"])
    check(grid.count == 3, "the grid has one cell per requested day")
    check(grid[1].dictations == 0, "a day with no record reads as zero")
    check(grid[2].characters == 15, "a recorded day keeps its counts")
    check(stats.busiestDay?.day == "2026-12-20", "the busiest day is the one with most dictations")

    // The stored shape must carry counts only.
    let data = try JSONEncoder().encode(stats)
    let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let encodedDays = (object?["days"] as? [[String: Any]]) ?? []
    check(encodedDays.count == 2, "both days are encoded")
    check(Set(encodedDays[0].keys) == ["day", "dictations", "characters", "shortPresses"],
          "only counts and the date are stored")

    let decoded = try JSONDecoder().decode(UsageStatistics.self, from: data)
    check(decoded == stats, "statistics round-trip through JSON")
}
try testUsageStatisticsCountOnly()


func testUsageStatisticsMergesDuplicateDays() throws {
    let stored = """
    {"days":[{"day":"2026-12-20","dictations":2,"characters":10,"shortPresses":1},
             {"day":"2026-12-20","dictations":3,"characters":5,"shortPresses":0}]}
    """
    let decoded = try JSONDecoder().decode(UsageStatistics.self, from: Data(stored.utf8))
    check(decoded.days.count == 1, "a repeated date is merged into one entry")
    check(decoded.days[0].dictations == 5, "the merged entry sums the dictations")
    check(decoded.days[0].characters == 15, "the merged entry sums the characters")
    check(decoded.days[0].shortPresses == 1, "the merged entry sums the short presses")
    let totals = decoded.total(from: "2026-12-20", to: "2026-12-20")
    check(totals.dictations == 5, "the total matches the merged entry")
    check(decoded.grid(calendarDays: ["2026-12-20"])[0].dictations == 5,
          "the grid shows the same count as the total")
}
try testUsageStatisticsMergesDuplicateDays()

print("TypelessCoreAIWorkflowTests passed")
