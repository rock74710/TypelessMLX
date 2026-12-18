import Cocoa
import Carbon
import TypelessCoreAIHotkeySupport
import TypelessCoreAIWorkflowSupport
import TypelessCoreAITextSupport

/// What a modifier press means.  The dictation hotkey always pastes the
/// recognized text; the translation hotkey pastes the selected language.
enum HotkeyRole {
    case dictation
    case translation
}

class HotkeyManager {
    static let shared = HotkeyManager()

    private struct PendingLinePaste {
        let id: UUID
        let text: String
        let originalTarget: PasteTarget
        var confirmation: PendingTargetConfirmation
    }

    private var appState: AppState?
    private var flagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var isRecording = false
    private var recordingStartTime: Date?
    private var overlay: RecordingOverlay?
    private var isShowingLineReturnPrompt = false
    private var pendingLinePaste: PendingLinePaste?
    private var pendingLinePasteTimeout: DispatchWorkItem?
    private let lock = NSLock()
    private var isProcessing = false
    /// Which hotkey modifiers are currently held, by key code.  Shared state
    /// would let one hotkey swallow the other hotkey's release event.
    private var pressedHotkeyKeyCodes: Set<Int> = []
    /// Which hotkey started the task in progress.  A second hotkey press from
    /// the other role is ignored while this one runs.
    private var activeHotkeyRole: HotkeyRole?
    private var taskOutputLanguage: OutputLanguage = .source
    private var taskTranslationEngine: TranslationEngineChoice = .appleTranslation
    private var taskSourceBadge = "原"
    private var hotkeyCaptureIsActive = false
    private var holdHotkeyState = HoldHotkeyState()
    private let lifecycle = DictationLifecycle()
    private var target: PasteTarget?
    private var taskModel: SpeechModel?
    private var taskLanguage: String?
    private var taskAudioURL: URL?
    private var taskDuration: TimeInterval = 0
    private var taskStopTime: Date?
    private var taskRoutingStartTime: Date?
    private var taskGainDB: Double = 0
    private var taskGainChanges: [Double] = []
    private var clippingWarning = false
    private var retrySourceID: UUID?
    private var timeout: DispatchWorkItem?
    private var breezePreview: BreezePreview?
    private var cohereStream: CohereStream?
    private var previewPlan = PreviewPunctuation()
    private var previewTask: Task<Void, Never>?
    private var previewResult: PunctuationRefinementOutcome?
    private var refinementTask: Task<Void, Never>?
    private var escapeMonitor: Any?
    private var localEscapeMonitor: Any?

    private init() {}

    func setup(appState: AppState) {
        self.appState = appState
        self.overlay = RecordingOverlay()
        setupMonitors()
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { DispatchQueue.main.async { self?.cancelCurrentTask() } }
        }
        localEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.hotkeyCaptureIsActive == false,
               self?.lifecycle.phase.isTerminal == false {
                self?.cancelCurrentTask()
                return nil
            }
            return event
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioDeviceLost),
            name: .audioDeviceLost,
            object: nil
        )
        logInfo("HotkeyManager", "Setup. keyCode=\(appState.hotkeyKeyCode), mode=\(appState.hotkeyMode)")
    }

    /// Temporarily suppress dictation events while the settings window is
    /// recording a replacement modifier.  The event monitors remain in place
    /// so changing a hotkey takes effect immediately without rebuilding them.
    func setHotkeyCaptureActive(_ active: Bool) {
        lock.lock()
        hotkeyCaptureIsActive = active
        if active {
            pressedHotkeyKeyCodes.removeAll()
        }
        lock.unlock()
    }

    @objc private func handleAudioDeviceLost() {
        logError("HotkeyManager", "Audio device lost during recording")
        guard let appState = appState else { return }
        handleFailure(appState: appState, message: "錄音裝置中斷，請重新連接麥克風")
    }

    private func setupMonitors() {
        // Global monitor — fires when other apps are focused
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.handleFlagsChanged(event)
        }
        // Local monitor — fires when our app is focused
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.handleFlagsChanged(event)
            return event
        }
        logInfo("HotkeyManager", "Flag monitors registered")
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        guard let appState = appState else { return }

        let keyCode = Int(event.keyCode)
        let definition: HotkeyDefinition
        let role: HotkeyRole
        if keyCode == appState.hotkeyDefinition.keyCode {
            definition = appState.hotkeyDefinition
            role = .dictation
        } else if let translation = appState.translationHotkeyDefinition, keyCode == translation.keyCode {
            definition = translation
            role = .translation
        } else {
            return
        }

        let modifierState = HotkeyModifierState(
            eventModifierFlagsRawValue: event.modifierFlags.rawValue
        )
        let isKeyPressed = definition.isKeyDown(for: modifierState)
        let mode = appState.hotkeyMode

        lock.lock()
        guard !hotkeyCaptureIsActive else {
            lock.unlock()
            return
        }
        // A flagsChanged monitor can receive duplicate state notifications
        // when multiple modifier keys are held.  Only one transition per
        // physical press/release may affect dictation.  The state is kept per
        // key code, so tapping one hotkey cannot swallow the other's release.
        let wasPressed = pressedHotkeyKeyCodes.contains(definition.keyCode)
        guard wasPressed != isKeyPressed else {
            lock.unlock()
            return
        }
        if isKeyPressed {
            pressedHotkeyKeyCodes.insert(definition.keyCode)
        } else {
            pressedHotkeyKeyCodes.remove(definition.keyCode)
        }
        lock.unlock()

        DispatchQueue.main.async {
            if let pending = self.pendingLinePaste {
                // Only the hotkey that produced this text confirms it, matching
                // the "press the hotkey again" prompt shown in the indicator.
                self.lock.lock()
                let owningRole = self.activeHotkeyRole ?? .dictation
                self.lock.unlock()
                if isKeyPressed, role == owningRole { self.confirmPendingLinePaste(pending.id) }
                return
            }
            self.lock.lock()
            let currentlyRecording = self.isRecording
            let processing = self.isProcessing
            let activeRole = self.activeHotkeyRole
            self.lock.unlock()

            // While one hotkey owns a task, the other must not interfere.
            if let activeRole, activeRole != role, currentlyRecording || processing { return }

            if mode == "hold" {
                // Hold-to-talk: press=start, release=stop
                if isKeyPressed && !currentlyRecording && !processing {
                    self.startRecording(role: role, forHold: true)
                } else if !isKeyPressed {
                    let action = self.holdHotkeyState.release()
                    if action == .cancelPreparation {
                        self.cancelCurrentTask()
                    } else if action == .stopRecording || (action == .ignore && currentlyRecording) {
                        self.stopRecordingAndTranscribe()
                    }
                }
            } else {
                // Toggle mode: each key-down toggles
                if isKeyPressed {  // key-down event
                    if !currentlyRecording && !processing {
                        self.startRecording(role: role)
                    } else if currentlyRecording {
                        self.stopRecordingAndTranscribe()
                    }
                }
                // key-up (isKeyPressed=false) is ignored in toggle mode
            }
        }
    }

    private func startRecording(role: HotkeyRole = .dictation, forHold: Bool = false) {
        guard let appState, appState.status == .idle else { return }
        lock.lock()
        guard !isRecording && !isProcessing else { lock.unlock(); return }
        if forHold, holdHotkeyState.startPreparation() != .startPreparation {
            lock.unlock()
            return
        }
        isProcessing = true
        activeHotkeyRole = role
        lock.unlock()
        // Target language and engine are fixed when recording starts, so
        // changing a setting mid-task cannot alter the running dictation.
        taskOutputLanguage = role == .translation ? appState.outputLanguage : .source
        taskTranslationEngine = appState.translationEngine
        taskSourceBadge = Self.sourceBadge(forRecognitionLanguage: appState.language)
        let id = lifecycle.begin()
        taskDuration = 0
        taskStopTime = nil
        taskRoutingStartTime = nil
        taskAudioURL = nil
        target = TextPaster.captureTarget()
        taskModel = appState.selectedModel
        taskLanguage = appState.language == "auto" ? nil : appState.language
        taskGainDB = appState.inputGainDB
        taskGainChanges = [taskGainDB]
        clippingWarning = false
        retrySourceID = nil
        prepareBackend(id) { [weak self] in self?.beginAudio(id, forHold: forHold) }
    }

    private func prepareBackend(_ id: UUID, ready: () -> Void) {
        guard lifecycle.isCurrent(id), let model = taskModel else { return }
        if model.modelType == CohereTranscriber.modelType {
            if let error = CohereTranscriber.preparationError {
                failTask(id, message: error)
                return
            }
            CoreAITranscriber.shared.stopFastWorker()
            CohereTranscriber.shared.prewarm()
        } else {
            CohereTranscriber.shared.cancel()
        }
        if model.modelType == CoreAITranscriber.modelType,
           let error = CoreAITranscriber.preparationError {
            failTask(id, message: error)
            return
        }
        if model.modelType == CoreAITranscriber.modelType {
            CoreAITranscriber.shared.prewarmFastWorker()
        }
        ready()
    }

    private func beginAudio(_ id: UUID, forHold: Bool = false) {
        guard let appState, lifecycle.isCurrent(id) else { return }
        if forHold, holdHotkeyState.preparationCompleted() != .beginRecording { return }
        appState.setStatus(.recording)
        recordingStartTime = Date()
        AudioRecorder.shared.setInputGainDB(appState.inputGainDB)
        if appState.showFloatingOverlay {
            showOverlay(text: "錄音中…按 Esc 取消", isRecording: true)
            AudioRecorder.shared.audioLevelHandler = { [weak self] level in self?.overlay?.updateAudioLevel(level) }
            AudioRecorder.shared.clippingHandler = { [weak self] ratio in
                DispatchQueue.main.async {
                    guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .recording else { return }
                    if ratio > 0.01 { self.clippingWarning = true
                        self.overlay?.updateLiveText("音訊削波，請降低輸入增益") }
                }
            }
        }
        let speculate = appState.enableTextRefinement && appState.previewPunctuation
        let preview: (String) -> Void = { [weak self] text in
            guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .recording else { return }
            if speculate, #available(macOS 26, *), !self.previewPlan.started,
               let state = self.appState, state.enableTextRefinement, state.previewPunctuation,
               let prefix = self.previewPlan.observe(self.prepareText(text, state).cleaned,
                                                     completedSegment: self.breezePreview != nil) {
                self.previewTask = Task { @MainActor [weak self] in
                    guard !Task.isCancelled else { return }
                    let result = await TextRefiner().refineDetailed(prefix)
                    guard !Task.isCancelled, let self, self.lifecycle.isCurrent(id) else { return }
                    self.previewResult = result
                }
            }
            self.overlay?.updateLiveText(self.clippingWarning ? "音訊削波，請降低輸入增益" : text)
        }
        if appState.breezePausePreview, taskModel?.modelType == CoreAITranscriber.modelType,
           let stream = CoreAITranscriber.shared.startPreview(preview) {
            breezePreview = stream
            let scheduler = stream.scheduler
            AudioRecorder.shared.audioBufferHandler = { scheduler.append($0) }
        } else if appState.cohereStreaming, taskModel?.modelType == CohereTranscriber.modelType,
           let stream = CohereTranscriber.shared.startStream(id: id, preview: preview) {
            cohereStream = stream
            let scheduler = stream.scheduler
            AudioRecorder.shared.audioBufferHandler = { scheduler.append($0) }
        } else {
            SpeechStreamer.shared.startStreaming(language: taskLanguage, previewPunctuation: speculate)
            SpeechStreamer.shared.liveTextHandler = preview
            AudioRecorder.shared.audioBufferHandler = { SpeechStreamer.shared.appendBuffer($0) }
        }
        guard AudioRecorder.shared.startRecording() else {
            failTask(id, message: "找不到可用的音訊輸入裝置，請連接或選擇麥克風")
            return
        }
        lock.lock(); isRecording = true; isProcessing = false; lock.unlock()
    }

    private func stopRecordingAndTranscribe() {
        guard let id = lifecycle.id, lifecycle.isCurrent(id), lifecycle.phase == .recording else { return }
        lock.lock()
        guard isRecording else { lock.unlock(); return }
        isRecording = false; isProcessing = true
        lock.unlock()
        taskStopTime = Date()
        taskDuration = Date().timeIntervalSince(recordingStartTime ?? Date())
        taskGainChanges = AudioRecorder.shared.gainChanges
        clearAudioHandlers()
        breezePreview?.scheduler.cancel()
        cohereStream?.scheduler.finish()
        SpeechStreamer.shared.stopStreaming()
        AudioRecorder.shared.stopRecording { [weak self] url in
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.lifecycle.isCurrent(id) else {
                    if let url { try? FileManager.default.removeItem(at: url) }
                    return
                }
                self.taskAudioURL = url
                guard url != nil else { self.failTask(id, message: "錄音失敗，未取得音訊檔案"); return }
                if self.taskDuration < 0.3 { self.cancelCurrentTask(); return }
                if let preview = self.breezePreview {
                    preview.finish { [weak self] in
                        guard let self, self.lifecycle.isCurrent(id) else { return }
                        self.breezePreview = nil
                        self.recognize(id)
                    }
                } else {
                    self.recognize(id)
                }
            }
        }
    }

    private func recognize(_ id: UUID) {
        guard let appState, lifecycle.isCurrent(id), let audio = taskAudioURL, let model = taskModel else { return }
        taskRoutingStartTime = Date()
        lifecycle.transition(id, to: .recognizing)
        appState.setStatus(.transcribing)
        if appState.showFloatingOverlay { showOverlay(text: "辨識中…按 Esc 取消", isRecording: false) }
        let seconds = model.modelType == CoreAITranscriber.modelType
            ? CoreAITranscriber.recognitionTimeout(for: audio) : 120
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .recognizing else { return }
            self.stopBackends()
            self.failTask(id, message: "辨識超過 \(seconds) 秒，可從歷史重試")
        }
        timeout = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: deadline)
        let completion: (Result<String, Error>) -> Void = { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .recognizing else { return }
                self.timeout?.cancel(); self.timeout = nil
                switch result {
                case .failure(let error): self.failTask(id, message: "辨識失敗：\(error.localizedDescription)")
                case .success(let raw):
                    guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        self.failTask(id, message: "未辨識到文字，可從歷史重試"); return
                    }
                    // 成功辨識後只需文字救援，立即移除音訊。
                    self.deleteTaskAudio()
                    self.processText(raw, id: id)
                }
            }
        }
        if model.modelType == "macos" {
            SpeechStreamer.shared.transcribe(audioURL: audio, language: taskLanguage,
                contextualStrings: appState.nativeSpeechContextualStrings, completion: completion)
        } else if model.modelType == CohereTranscriber.modelType {
            if let stream = cohereStream {
                stream.collect(wav: audio) { [weak self] text in
                    guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .recognizing else { return }
                    self.cohereStream = nil
                    if let text {
                        logInfo("Cohere", "Streaming final accepted")
                        completion(.success(text))
                    } else {
                        logInfo("Cohere", "Streaming fallback to WAV")
                        CohereTranscriber.shared.transcribe(audioURL: audio, completion: completion)
                    }
                }
            } else {
                CohereTranscriber.shared.transcribe(audioURL: audio, completion: completion)
            }
        } else {
            CoreAITranscriber.shared.transcribe(audioURL: audio, completion: completion)
        }
    }

    private func clearPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewResult = nil
        previewPlan = PreviewPunctuation()
    }

    private func prepareText(_ raw: String, _ appState: AppState) -> (substituted: String, cleaned: String) {
        let substituted = appState.enableVocabularyReplacements ? DictionaryService.shared.applyReplacements(raw) : raw
        let cleanup = appState.removeFillers ? TextCleanup.removingHesitations(substituted) : substituted
        let beforeRefinement = cleanup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? substituted : cleanup
        return (substituted, beforeRefinement)
    }

    private func processText(_ raw: String, id: UUID) {
        guard let appState, lifecycle.isCurrent(id) else { return }
        lifecycle.transition(id, to: .refining)
        appState.setStatus(.refining)
        let (substituted, beforeRefinement) = prepareText(raw, appState)
        // A translated result replaces punctuation refinement: the refiner
        // validates Chinese word order and would reject every translation.
        if taskOutputLanguage.requiresTranslation {
            clearPreview()
            translateAndDeliver(
                raw: raw,
                substituted: substituted,
                source: beforeRefinement,
                target: taskOutputLanguage,
                engine: taskTranslationEngine,
                sourceLanguageCode: taskLanguage,
                id: id
            )
            return
        }
        let match = appState.previewPunctuation ? previewResult.flatMap {
            PreviewPunctuation.Match($0, final: beforeRefinement)
        } : nil
        if appState.previewPunctuation && appState.enableTextRefinement {
            logInfo("HotkeyManager", "Preview punctuation started=\(previewPlan.started) matched=\(match != nil)")
        }
        clearPreview()
        let finish: (String) -> Void = { [weak self] final in
            guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .refining else { return }
            self.deliver(raw: raw, substituted: substituted, final: final, id: id)
        }
        if appState.enableTextRefinement, #available(macOS 26, *) {
            refinementTask = Task {
                let outcome: PunctuationRefinementOutcome
                if let match {
                    let suffix = match.tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil : await TextRefiner().refineDetailed(match.tail)
                    outcome = match.combine(suffix)
                } else {
                    outcome = await TextRefiner.shared.refineDetailed(beforeRefinement)
                }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.lifecycle.isCurrent(id), self.lifecycle.phase == .refining else { return }
                    let note: String?
                    if outcome.failure == .timeout { note = "標點整理逾時，已保留整理前文字。" }
                    else if outcome.failure != nil { note = "標點整理未通過或不可用，已保留整理前文字。" }
                    else { note = nil }
                    self.deliver(raw: raw, substituted: substituted, final: outcome.text, id: id, note: note)
                }
            }
        } else { finish(beforeRefinement) }
    }

    /// Runs the selected translation engine, then delivers the result.  Any
    /// failure delivers the untranslated text with a short notice.
    private func translateAndDeliver(
        raw: String,
        substituted: String,
        source: String,
        target: OutputLanguage,
        engine: TranslationEngineChoice,
        sourceLanguageCode: String?,
        id: UUID
    ) {
        if appState?.showFloatingOverlay == true {
            showOverlay(text: "翻譯成\(target.displayName)…按 Esc 取消", isRecording: false)
        }
        refinementTask = Task { [weak self] in
            let outcome = await TextTranslator.shared.translate(
                source,
                to: target,
                engine: engine,
                sourceLanguageCode: sourceLanguageCode
            )
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                guard self.lifecycle.isCurrent(id), self.lifecycle.phase == .refining else { return }
                self.deliver(
                    raw: raw,
                    substituted: substituted,
                    final: outcome.text,
                    id: id,
                    note: outcome.failureNote
                )
            }
        }
    }

    private func deliver(raw: String, substituted: String, final: String, id: UUID, note: String? = nil) {
        guard let appState, lifecycle.isCurrent(id) else { return }
        logFinalLatency()
        lifecycle.transition(id, to: .awaitingInput)
        appState.setStatus(.awaitingInput)
        let entry = TranscriptionEntry(id: id, text: final, duration: taskDuration,
            model: taskModel?.id ?? "", originalText: raw, substitutedText: substituted,
            refinedText: final, failureReason: note, gainDB: taskGainDB, gainChanges: taskGainChanges)
        appState.addToHistory(entry)
        if retrySourceID != nil {
            appState.updateHistory(id) { $0.phase = .awaitingInput; $0.delivery = .retained }
            finishTask(id, phase: .completed)
            return
        }
        let originalTarget = target
        TextPaster.shared.pasteText(final, target: originalTarget,
            isCurrent: { [weak self] in self?.lifecycle.isCurrent(id) == true },
            onWaitingForTarget: { [weak self] in
                guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .awaitingInput,
                      self.appState?.showFloatingOverlay == true, self.overlay != nil else { return false }
                self.isShowingLineReturnPrompt = true
                self.overlay?.updateLiveText("請切回原本的 LINE 輸入框")
                return true
            },
            onNeedsTargetConfirmation: { [weak self] in
                guard let self, self.lifecycle.isCurrent(id), self.lifecycle.phase == .awaitingInput,
                      self.appState?.showFloatingOverlay == true, self.overlay != nil,
                      let originalTarget,
                      originalTarget.bundleIdentifier == TextPaster.lineBundleIdentifier,
                      originalTarget.field != nil else { return false }
                return self.requestLinePasteConfirmation(id: id, text: final, target: originalTarget)
            }) { [weak self] outcome in
            guard let self, self.lifecycle.isCurrent(id) else { return }
            if self.pendingLinePaste?.id == id {
                appState.updateHistory(id) { $0.delivery = .retained; $0.phase = .awaitingInput }
                return
            }
            self.completePaste(id: id, appState: appState, outcome: outcome)
        }
    }

    private func requestLinePasteConfirmation(id: UUID, text: String, target: PasteTarget) -> Bool {
        guard pendingLinePaste == nil,
              lifecycle.isCurrent(id), lifecycle.phase == .awaitingInput,
              appState?.showFloatingOverlay == true, overlay != nil else { return false }
        pendingLinePasteTimeout?.cancel()
        let confirmation = PendingTargetConfirmation(processID: target.pid,
            startedAt: ProcessInfo.processInfo.systemUptime, lifetime: 30)
        pendingLinePaste = PendingLinePaste(id: id, text: text, originalTarget: target,
                                            confirmation: confirmation)
        let timeout = DispatchWorkItem { [weak self] in self?.expirePendingLinePaste(id) }
        pendingLinePasteTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: timeout)
        isShowingLineReturnPrompt = true
        overlay?.updateLiveText("確認 LINE 輸入框後，再按一次聽寫快捷鍵貼上")
        logInfo("HotkeyManager", "LINE paste awaits explicit target confirmation")
        return true
    }

    private func expirePendingLinePaste(_ id: UUID) {
        guard let pending = pendingLinePaste, pending.id == id,
              lifecycle.isCurrent(id) else { return }
        var confirmation = pending.confirmation
        confirmation.cancel()
        pendingLinePaste = nil
        pendingLinePasteTimeout = nil
        appState?.updateHistory(id) { $0.delivery = .retained; $0.phase = .awaitingInput }
        appState?.showError("尚未確認 LINE 輸入框。文字已保留在歷史。")
        finishTask(id, phase: .completed)
    }

    private func confirmPendingLinePaste(_ id: UUID) {
        guard var pending = pendingLinePaste, pending.id == id,
              lifecycle.isCurrent(id), lifecycle.phase == .awaitingInput else { return }
        guard let appState,
              let confirmedTarget = TextPaster.captureConfirmedLineTarget(expectedPID: pending.originalTarget.pid) else {
            logInfo("HotkeyManager", "LINE paste confirmation ignored: no current nonsecure text area")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard pending.confirmation.consume(at: now, currentProcessID: confirmedTarget.pid,
                                           targetIsValid: true) else {
            expirePendingLinePaste(id)
            return
        }
        pendingLinePasteTimeout?.cancel()
        pendingLinePasteTimeout = nil
        pendingLinePaste = nil
        TextPaster.shared.pasteText(pending.text, target: confirmedTarget,
            isCurrent: { [weak self] in self?.lifecycle.isCurrent(id) == true },
            onWaitingForTarget: { false },
            onNeedsTargetConfirmation: { false }) { [weak self] outcome in
            guard let self, self.lifecycle.isCurrent(id) else { return }
            self.completePaste(id: id, appState: appState, outcome: outcome)
        }
    }

    private func completePaste(id: UUID, appState: AppState, outcome: DeliveryResult) {
        guard lifecycle.isCurrent(id) else { return }
        appState.updateHistory(id) {
            $0.delivery = outcome
            $0.phase = outcome == .sent ? .completed : (outcome == .cancelled ? .cancelled : .awaitingInput)
        }
        if outcome == .failed {
            appState.showError("未送出貼上。請檢查輔助使用權限，或在歷史按「複製」。")
        } else if outcome == .retained {
            appState.showError("輸入目標已變更或無法確認。請在歷史按「複製」。")
        } else if outcome == .blocked {
            appState.showError("安全輸入啟用中，未貼上或複製。結果已保留在歷史。")
        }
        finishTask(id, phase: outcome == .cancelled ? .cancelled : .completed)
    }

    func retryHistory(_ entry: TranscriptionEntry) {
        appState?.refreshRecoveryReferences()
        guard let appState, appState.status == .idle, let recoveryID = entry.recoveryID,
              let audio = appState.recoveryStore?.url(for: recoveryID) else {
            appState?.showError("救援錄音已過期或目前正在處理")
            return
        }
        let id = lifecycle.begin()
        retrySourceID = entry.id
        target = nil
        taskAudioURL = audio
        taskDuration = entry.duration
        taskStopTime = Date()
        taskRoutingStartTime = nil
        taskGainDB = entry.gainDB ?? 0
        taskGainChanges = entry.gainChanges ?? [taskGainDB]
        taskModel = AppState.availableModels.first { $0.id == entry.model } ?? appState.selectedModel
        taskLanguage = appState.language == "auto" ? nil : appState.language
        // A retry from history reproduces the recognized text, not a translation.
        taskOutputLanguage = .source
        lock.lock(); isProcessing = true; lock.unlock()
        prepareBackend(id) { [weak self] in self?.recognize(id) }
    }

    func cancelCurrentTask() {
        guard let appState, let id = lifecycle.id, lifecycle.isCurrent(id) else { return }
        // 先使識別碼失效，再停止會觸發回呼的資源。
        lifecycle.finish(id, phase: .cancelled)
        timeout?.cancel(); timeout = nil
        refinementTask?.cancel(); refinementTask = nil
        appState.updateHistory(id) { $0.phase = .cancelled; $0.delivery = .cancelled }
        deleteTaskAudio()
        clearAudioHandlers()
        AudioRecorder.shared.forceReset()
        stopBackends()
        resetState()
        appState.setStatus(.idle)
        overlay?.hide()
    }

    private func failTask(_ id: UUID, message: String) {
        guard let appState, lifecycle.isCurrent(id) else { return }
        logFinalLatency()
        var recovery: String?
        var failureMessage = message
        if let audio = taskAudioURL {
            if let source = retrySourceID {
                recovery = appState.history.first(where: { $0.id == source })?.recoveryID
            } else if appState.retainFailedAudio {
                do { recovery = try appState.recoveryStore?.retain(audio) }
                catch { logError("Recovery", "保存失敗：\(error)") }
                if recovery == nil { failureMessage += "；錄音未能保存，請重新錄音。" }
            }
            if retrySourceID == nil { try? FileManager.default.removeItem(at: audio) }
        }
        taskAudioURL = nil
        appState.addToHistory(TranscriptionEntry(id: id, text: "", duration: taskDuration,
            model: taskModel?.id ?? appState.selectedModelID, delivery: .failed, failureReason: failureMessage,
            recoveryID: recovery, phase: .failed, gainDB: taskGainDB))
        appState.refreshRecoveryReferences()
        clearAudioHandlers()
        AudioRecorder.shared.forceReset()
        SpeechStreamer.shared.cancelStreaming()
        SpeechStreamer.shared.cancelTranscription()
        appState.showError(failureMessage)
        finishTask(id, phase: .failed)
    }

    private func deleteTaskAudio() {
        if let url = taskAudioURL { try? FileManager.default.removeItem(at: url) }
        if let source = retrySourceID, let appState {
            appState.updateHistory(source) { $0.recoveryID = nil }
        }
        taskAudioURL = nil
        appState?.refreshRecoveryReferences()
    }
    private func stopBackends() {
        SpeechStreamer.shared.cancelStreaming()
        SpeechStreamer.shared.cancelTranscription()
        CoreAITranscriber.shared.cancel()
        CohereTranscriber.shared.cancel()
    }
    private func logFinalLatency() {
        guard let stopped = taskStopTime, let routed = taskRoutingStartTime else { return }
        let total = Date().timeIntervalSince(stopped)
        let routing = Date().timeIntervalSince(routed)
        logInfo("HotkeyManager", "Final result telemetry: model=\(taskModel?.id ?? "") keyUpToFinal=\(String(format: "%.3f", total))s routing=\(String(format: "%.3f", routing))s gainDB=\(taskGainDB)")
    }
    /// One character naming the recognition language, for the indicator badge.
    static func sourceBadge(forRecognitionLanguage code: String) -> String {
        if code.hasPrefix("ja") { return "日" }
        if code.hasPrefix("en") { return "英" }
        if code.hasPrefix("ko") { return "韓" }
        return "中"
    }

    private func showOverlay(text: String, isRecording: Bool) {
        let labelled = taskOutputLanguage.requiresTranslation
            ? "\(taskSourceBadge)→\(taskOutputLanguage.shortBadge) · \(text)"
            : text
        overlay?.show(text: labelled, isRecording: isRecording)
        overlay?.updateLiveText(labelled)
    }
    private func clearAudioHandlers() {
        AudioRecorder.shared.audioLevelHandler = nil
        AudioRecorder.shared.audioBufferHandler = nil
        AudioRecorder.shared.clippingHandler = nil
    }
    private func finishTask(_ id: UUID, phase: DictationPhase) {
        guard lifecycle.finish(id, phase: phase) else { return }
        timeout?.cancel(); timeout = nil
        refinementTask = nil
        clearAudioHandlers()
        SpeechStreamer.shared.cancelStreaming()
        resetState()
        overlay?.hide()
        appState?.setStatus(.idle)
    }
    private func handleFailure(appState: AppState, message: String) {
        guard let id = lifecycle.id else { return }
        failTask(id, message: message)
    }
    private func resetState() {
        breezePreview?.cancel()
        breezePreview = nil
        cohereStream?.cancel()
        cohereStream = nil
        clearPreview()
        lock.lock()
        isRecording = false; isProcessing = false; recordingStartTime = nil
        activeHotkeyRole = nil
        lock.unlock()
        taskOutputLanguage = .source
        taskSourceBadge = "原"
        pendingLinePasteTimeout?.cancel()
        pendingLinePasteTimeout = nil
        pendingLinePaste?.confirmation.cancel()
        pendingLinePaste = nil
        if isShowingLineReturnPrompt {
            overlay?.updateLiveText("")
            isShowingLineReturnPrompt = false
        }
        holdHotkeyState.reset()
        taskAudioURL = nil; target = nil; retrySourceID = nil
    }
    deinit {
        for monitor in [flagsMonitor, localFlagsMonitor, escapeMonitor, localEscapeMonitor] {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
        NotificationCenter.default.removeObserver(self)
    }
}
