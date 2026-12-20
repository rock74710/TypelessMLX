import Cocoa

public enum PasteEligibility { case allowed, targetChanged, waitForTarget, needsTargetConfirmation, secure, missingPermission }

public enum PasteTargetFact: String, CaseIterable, Hashable {
    case window
    case field
    case selection
}

/// Report captured facts that no longer match. Missing capture facts are not checks.
public func mismatchedCapturedTargetFacts(_ checks: [PasteTargetFact: Bool]) -> [PasteTargetFact] {
    PasteTargetFact.allCases.filter { checks[$0] == false }
}

/// Permit a bounded foreground wait only for a known app with a captured field.
public func shouldWaitForForegroundReturn(capturedBundleIdentifier: String?,
                                          currentBundleIdentifier: String?,
                                          capturedFieldAvailable: Bool,
                                          waitableBundleIdentifier: String) -> Bool {
    capturedFieldAvailable && capturedBundleIdentifier == waitableBundleIdentifier &&
        currentBundleIdentifier != nil && currentBundleIdentifier != capturedBundleIdentifier
}

/// Request explicit user confirmation only for a field-only LINE mismatch.
public func canRequestLineTargetConfirmation(capturedBundleIdentifier: String?,
                                             currentBundleIdentifier: String?,
                                             sameProcess: Bool,
                                             capturedFieldAvailable: Bool,
                                             currentFieldIsTextArea: Bool,
                                             mismatchedFacts: [PasteTargetFact],
                                             lineBundleIdentifier: String) -> Bool {
    capturedBundleIdentifier == lineBundleIdentifier &&
        currentBundleIdentifier == lineBundleIdentifier &&
        sameProcess && capturedFieldAvailable && currentFieldIsTextArea &&
        mismatchedFacts == [.field]
}

/// One-shot confirmation ticket for a result pending in its original process.
public struct PendingTargetConfirmation {
    public let processID: pid_t
    public let deadline: TimeInterval
    private var active = true
    private var consumed = false

    public init(processID: pid_t, startedAt: TimeInterval, lifetime: TimeInterval = 30) {
        self.processID = processID
        deadline = startedAt + max(0, lifetime)
    }

    public func isExpired(at monotonicTime: TimeInterval) -> Bool {
        !active || monotonicTime >= deadline
    }

    public mutating func consume(at monotonicTime: TimeInterval, currentProcessID: pid_t,
                                 targetIsValid: Bool) -> Bool {
        guard active, !consumed, monotonicTime < deadline,
              currentProcessID == processID, targetIsValid else { return false }
        consumed = true
        return true
    }

    public mutating func cancel() { active = false }
}

/// 在主執行緒序列化，包含還原等待期間。測試使用獨立剪貼簿與注入排程。
public final class PasteTransaction {
    public typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]
    private struct Job {
        let text: String
        let eligibility: () -> PasteEligibility
        let isCurrent: () -> Bool
        let onWaitingForTarget: () -> Bool
        let onNeedsTargetConfirmation: () -> Bool
        let completion: (DeliveryResult) -> Void
    }
    private let board: NSPasteboard
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private let send: () -> Bool
    private let diagnose: (String) -> Void
    private let monotonicTime: () -> TimeInterval
    private let targetWaitDuration: TimeInterval
    private let targetPollInterval: TimeInterval
    private let ownerType = NSPasteboard.PasteboardType("com.typelessmlx.paste-owner")
    private var jobs: [Job] = []
    private var active = false

    public init(pasteboard: NSPasteboard, schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void,
                send: @escaping () -> Bool, diagnose: @escaping (String) -> Void = { _ in },
                monotonicTime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                targetWaitDuration: TimeInterval = 30, targetPollInterval: TimeInterval = 0.25) {
        board = pasteboard; self.schedule = schedule; self.send = send; self.diagnose = diagnose
        self.monotonicTime = monotonicTime
        self.targetWaitDuration = max(0, targetWaitDuration)
        self.targetPollInterval = max(0.01, targetPollInterval)
    }
    public func enqueue(_ text: String, eligibility: @escaping () -> PasteEligibility,
                        isCurrent: @escaping () -> Bool, onWaitingForTarget: @escaping () -> Bool = { false },
                        onNeedsTargetConfirmation: @escaping () -> Bool = { false },
                        completion: @escaping (DeliveryResult) -> Void) {
        jobs.append(Job(text: text, eligibility: eligibility, isCurrent: isCurrent,
                        onWaitingForTarget: onWaitingForTarget,
                        onNeedsTargetConfirmation: onNeedsTargetConfirmation, completion: completion))
        startNext()
    }
    private func startNext() {
        guard !active, !jobs.isEmpty else { return }
        active = true
        let job = jobs.removeFirst()
        preflight(job, waitDeadline: nil)
    }
    private func preflight(_ job: Job, waitDeadline: TimeInterval?) {
        guard job.isCurrent() else { complete(job, with: .cancelled); return }
        let eligibility = job.eligibility()
        if let waitDeadline, monotonicTime() >= waitDeadline {
            switch eligibility {
            case .allowed, .needsTargetConfirmation:
                diagnose("target_return_wait_timed_out")
                complete(job, with: .retained)
                return
            default:
                break
            }
        }
        switch eligibility {
        case .allowed:
            stagePasteboard(for: job)
        case .secure:
            complete(job, with: .blocked)
        case .targetChanged:
            complete(job, with: .retained)
        case .needsTargetConfirmation:
            let promptShown = job.onNeedsTargetConfirmation()
            diagnose(promptShown ? "line_target_confirmation_requested" : "line_target_confirmation_unavailable")
            complete(job, with: .retained)
        case .missingPermission:
            complete(job, with: .failed)
        case .waitForTarget:
            let deadline = waitDeadline ?? (monotonicTime() + targetWaitDuration)
            let remaining = deadline - monotonicTime()
            guard remaining > 0 else {
                diagnose("target_return_wait_timed_out")
                complete(job, with: .retained)
                return
            }
            if waitDeadline == nil {
                guard job.onWaitingForTarget() else {
                    diagnose("target_return_wait_prompt_unavailable")
                    complete(job, with: .retained)
                    return
                }
                diagnose("waiting_for_original_target")
            }
            let delay = min(targetPollInterval, remaining)
            schedule(delay) { [self] in preflight(job, waitDeadline: deadline) }
        }
    }
    private func complete(_ job: Job, with result: DeliveryResult) {
        job.completion(result)
        endJob()
    }
    private func stagePasteboard(for job: Job) {
        let originalVersion = board.changeCount
        let snapshot: Snapshot = board.pasteboardItems?.map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        } ?? []
        guard board.changeCount == originalVersion else {
            diagnose("pasteboard_changed_during_snapshot")
            job.completion(.retained); endJob(); return
        }
        let owner = UUID().uuidString
        let item = NSPasteboardItem()
        item.setString(job.text, forType: .string)
        item.setString(owner, forType: ownerType)
        let clearedVersion = board.clearContents()
        guard board.writeObjects([item]) else {
            diagnose("pasteboard_write_failed")
            if board.changeCount == clearedVersion { writeSnapshot(snapshot) }
            job.completion(.failed); endJob(); return
        }
        let version = board.changeCount
        schedule(0.2) { [self] in
            if let result = resultAfterStaging(job) {
                restore(snapshot, version: version, owner: owner)
                job.completion(result); endJob(); return
            }
            guard owns(version: version, owner: owner) else {
                diagnose("pasteboard_ownership_changed_before_paste")
                job.completion(.retained); endJob(); return
            }
            guard send() else {
                diagnose("paste_event_failed")
                restore(snapshot, version: version, owner: owner)
                job.completion(.failed); endJob(); return
            }
            // 事件已送出。不宣稱目標接收，不自動重試。
            job.completion(.sent)
            schedule(2) { [self] in
                restore(snapshot, version: version, owner: owner)
                endJob()
            }
        }
    }
    private func resultAfterStaging(_ job: Job) -> DeliveryResult? {
        guard job.isCurrent() else { return .cancelled }
        switch job.eligibility() {
        case .allowed: return nil
        case .secure: return .blocked
        case .targetChanged: return .retained
        case .needsTargetConfirmation:
            diagnose("target_changed_after_pasteboard_staging")
            return .retained
        case .waitForTarget:
            diagnose("target_changed_after_pasteboard_staging")
            return .retained
        case .missingPermission: return .failed
        }
    }
    private func owns(version: Int, owner: String) -> Bool {
        board.changeCount == version && board.string(forType: ownerType) == owner
    }
    private func restore(_ snapshot: Snapshot, version: Int, owner: String) {
        guard owns(version: version, owner: owner) else { return }
        writeSnapshot(snapshot)
    }
    private func writeSnapshot(_ snapshot: Snapshot) {
        board.clearContents()
        let items = snapshot.map { values -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in values { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { board.writeObjects(items) }
    }
    private func endJob() { active = false; startNext() }
}
