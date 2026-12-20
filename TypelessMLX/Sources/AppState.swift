import SwiftUI
import Combine
import AVFoundation
import TypelessCoreAIHotkeySupport
import TypelessCoreAISpeechBackendPolicy
import TypelessCoreAIWorkflowSupport
import TypelessCoreAIAudioTapSupport
import TypelessCoreAITextSupport

enum AppStatus: String {
    case idle = "待機中"
    case recording = "錄音中..."
    case transcribing = "辨識中..."
    case refining = "整理中..."
    case awaitingInput = "等待輸入..."
}

enum PermissionState: String {
    case ready = "🟢 就緒"
    case missingPermissions = "🟡 缺少權限"
}

typealias TranscriptionEntry = TranscriptionRecord

struct SpeechModel: Identifiable {
    let id: String
    let description: String
    let modelType: String
}

class AppState: ObservableObject {
    static let shared = AppState()

    @Published var status: AppStatus = .idle {
        didSet { logInfo("AppState", "Status: \(oldValue.rawValue) → \(status.rawValue)") }
    }
    @Published var errorMessage: String?
    @Published var history: [TranscriptionEntry] = []
    @Published var permissionState: PermissionState = .missingPermissions
    @Published var hasMicPermission: Bool = false
    @Published var hasAccessibilityPermission: Bool = false
    // Settings (persisted via AppStorage)
    static let defaultModelID = "macos-speech"
    @AppStorage("selectedModelID") var selectedModelID: String = AppState.defaultModelID
    @AppStorage("showFloatingOverlay") var showFloatingOverlay: Bool = true
    @AppStorage("playSounds") var playSounds: Bool = false
    @AppStorage("launchAtLogin") var launchAtLogin: Bool = false
    @AppStorage("hotkeyKeyCode") var hotkeyKeyCode: Int = HotkeyDefinition.defaultDefinition.keyCode { // Right Option
        didSet {
            // Keep direct writes safe as well as values loaded during init.
            // This preserves the old AppStorage key while preventing an
            // invalid legacy value from disabling the global listener.
            guard HotkeyDefinition.isSupportedKeyCode(hotkeyKeyCode) else {
                logWarn(
                    "AppState",
                    "Unsupported persisted hotkey key code \(hotkeyKeyCode); falling back to Right Option"
                )
                hotkeyKeyCode = HotkeyDefinition.defaultDefinition.keyCode
                return
            }
            // A second hotkey may not reuse the dictation key.
            let sanitized = HotkeyDefinition.sanitizedTranslationKeyCode(
                translationHotkeyKeyCode,
                primaryKeyCode: hotkeyKeyCode
            )
            if sanitized != translationHotkeyKeyCode { translationHotkeyKeyCode = sanitized }
        }
    }
    @AppStorage("language") var language: String = "auto"
    @AppStorage("hotkeyMode") var hotkeyMode: String = "toggle"  // "toggle", "hold" or "doubleTap"
    /// Shortest press that starts hold-to-talk recording (A-064).  A brief
    /// brush against the modifier key starts nothing at all.
    @AppStorage("hotkeyMinimumPressSeconds") var hotkeyMinimumPressSeconds: Double = 0.2 {
        didSet {
            let clamped = min(max(hotkeyMinimumPressSeconds, 0), 1)
            if clamped != hotkeyMinimumPressSeconds { hotkeyMinimumPressSeconds = clamped }
        }
    }
    /// Insert a space where Chinese meets Latin letters or digits (A-064).
    /// Off by default, so an upgrade changes no delivered text.
    @AppStorage("insertCJKLatinSpace") var insertCJKLatinSpace: Bool = false
    /// Local usage counts (A-065).  Counts and dates only; no dictated text is
    /// stored, and nothing leaves this Mac.
    @AppStorage("collectUsageStatistics") var collectUsageStatistics: Bool = true
    @AppStorage("maxHistoryCount") var maxHistoryCount: Int = 50
    @AppStorage("inputDeviceUID") var inputDeviceUID: String = ""  // empty = system default
    @AppStorage("breezePausePreview") var breezePausePreview = false
    @AppStorage("cohereStreaming") var cohereStreaming = false
    @AppStorage("previewPunctuation") var previewPunctuation: Bool = false
    @AppStorage("enableTextRefinement") var enableTextRefinement: Bool = true
    @AppStorage("inputGainDB") var inputGainDB: Double = 0 {
        didSet {
            let normalized = AudioGainProcessor.normalizedGain(inputGainDB)
            if normalized != inputGainDB { inputGainDB = normalized }
        }
    }
    @AppStorage("retainFailedAudio") var retainFailedAudio: Bool = true {
        didSet { if !retainFailedAudio { clearRecoveryAudio() } }
    }
    @AppStorage("enableVocabularyReplacements") var enableVocabularyReplacements: Bool = true
    @AppStorage("removeFillers") var removeFillers: Bool = false
    /// Snippet expansion (A-053).  On by default; with no snippets stored it
    /// changes nothing, so upgrades keep the 1.4.0 behavior.
    @AppStorage("enableSnippets") var enableSnippets: Bool = true
    /// Context awareness (A-053).  Off by default: it reads text out of other
    /// applications, so it must be turned on deliberately.
    @AppStorage("enableContextAwareness") var enableContextAwareness: Bool = false
    @AppStorage("contextExcludedBundleIDs") var contextExcludedBundleIDsRaw: String =
        ContextPrivacyPolicy.defaultExcludedBundleIDs.joined(separator: "\n")
    // Translation output (A-051).  Defaults keep the 1.3.0 behavior.
    @AppStorage("outputLanguage") var outputLanguageRaw: String = OutputLanguage.source.rawValue
    @AppStorage("translationEngine") var translationEngineRaw: String = TranslationEngineChoice.appleTranslation.rawValue
    @AppStorage("translationHotkeyKeyCode") var translationHotkeyKeyCode: Int = HotkeyDefinition.translationDisabledKeyCode {
        didSet {
            let sanitized = HotkeyDefinition.sanitizedTranslationKeyCode(
                translationHotkeyKeyCode,
                primaryKeyCode: hotkeyKeyCode
            )
            guard sanitized != translationHotkeyKeyCode else { return }
            logWarn(
                "AppState",
                "Rejected translation hotkey key code \(translationHotkeyKeyCode); disabling the translation hotkey"
            )
            translationHotkeyKeyCode = sanitized
        }
    }

    /// Voice command mode (A-053).  Disabled until the user assigns a key, so
    /// no new key does anything after an upgrade.
    @AppStorage("commandHotkeyKeyCode") var commandHotkeyKeyCode: Int = HotkeyDefinition.commandDisabledKeyCode {
        didSet {
            let sanitized = HotkeyDefinition.sanitizedCommandKeyCode(
                commandHotkeyKeyCode,
                primaryKeyCode: hotkeyKeyCode,
                translationKeyCode: translationHotkeyKeyCode
            )
            guard sanitized != commandHotkeyKeyCode else { return }
            logWarn(
                "AppState",
                "Rejected command hotkey key code \(commandHotkeyKeyCode); disabling the command hotkey"
            )
            commandHotkeyKeyCode = sanitized
        }
    }

    /// The command hotkey, or nil when it is disabled or collides with the
    /// dictation or translation hotkey.  Dictation wins, then translation.
    var commandHotkeyDefinition: HotkeyDefinition? {
        HotkeyDefinition.commandDefinition(
            forKeyCode: commandHotkeyKeyCode,
            primaryKeyCode: hotkeyKeyCode,
            translationKeyCode: translationHotkeyKeyCode
        )
    }

    /// The language the next dictation pastes in when the translation hotkey
    /// is used.  `source` means no translation at all.
    var outputLanguage: OutputLanguage {
        get { OutputLanguage.from(rawValue: outputLanguageRaw) }
        set { outputLanguageRaw = newValue.rawValue }
    }

    /// Choosing a target language with no translation hotkey would leave the
    /// feature unreachable, so a usable key is assigned automatically.  Returns
    /// the assigned hotkey so the caller can tell the user about it.
    @discardableResult
    func assignDefaultTranslationHotkeyIfNeeded() -> HotkeyDefinition? {
        guard outputLanguage.requiresTranslation,
              translationHotkeyKeyCode == HotkeyDefinition.translationDisabledKeyCode else {
            return nil
        }
        let suggested = HotkeyDefinition.defaultTranslationKeyCode(
            primaryKeyCode: hotkeyKeyCode,
            commandKeyCode: commandHotkeyKeyCode
        )
        guard suggested != HotkeyDefinition.translationDisabledKeyCode else { return nil }
        translationHotkeyKeyCode = suggested
        logInfo("AppState", "Assigned default translation hotkey key code \(suggested)")
        return HotkeyDefinition.definition(forKeyCode: suggested)
    }

    var translationEngine: TranslationEngineChoice {
        get { TranslationEngineChoice.from(rawValue: translationEngineRaw) }
        set { translationEngineRaw = newValue.rawValue }
    }

    /// The complete, validated hotkey description shared by the settings UI,
    /// event monitor and status-bar menu.
    var hotkeyDefinition: HotkeyDefinition {
        HotkeyDefinition.sanitizedDefinition(forKeyCode: hotkeyKeyCode)
    }

    /// The optional second hotkey that pastes a translation.  `nil` when the
    /// user has not assigned one.
    var translationHotkeyDefinition: HotkeyDefinition? {
        HotkeyDefinition.translationDefinition(
            forKeyCode: translationHotkeyKeyCode,
            primaryKeyCode: hotkeyKeyCode
        )
    }

    static let availableModels: [SpeechModel] = [
        SpeechModel(
            id: "macos-speech",
            description: "macOS 新語音辨識（26+）／相容模式",
            modelType: "macos"
        ),
        SpeechModel(
            id: "breeze-asr-25-coreai",
            description: "Breeze-ASR-25 Core AI（macOS 27+，中文，支援長錄音）",
            modelType: CoreAITranscriber.modelType
        ),
        SpeechModel(
            id: "cohere-transcribe-2-mlx-8bit",
            description: "Cohere Transcribe 2B MLX（8-bit，繁體中文）",
            modelType: CohereTranscriber.modelType
        ),
    ]

    var selectedModel: SpeechModel {
        Self.availableModels.first { $0.id == selectedModelID } ?? Self.availableModels[0]
    }

    /// The native speech backend accepts a bounded glossary. Keep the
    /// normalization here so the same limits apply regardless of which
    /// native implementation is selected at runtime.
    /// Applications whose text is never read for recognition hints.
    var contextExcludedBundleIDs: Set<String> {
        ContextPrivacyPolicy.excludedBundleIDs(fromStoredList: contextExcludedBundleIDsRaw)
    }

    var nativeSpeechContextualStrings: [String] {
        SpeechBackendPolicy.normalizedContextualStrings(
            DictionaryService.shared.terms,
            maxCount: 40,
            maxLength: 80
        )
    }

    private init() {
        let persistedHotkeyKeyCode = hotkeyKeyCode
        if !HotkeyDefinition.isSupportedKeyCode(persistedHotkeyKeyCode) {
            logWarn(
                "AppState",
                "Unsupported persisted hotkey key code \(persistedHotkeyKeyCode); falling back to Right Option"
            )
            hotkeyKeyCode = HotkeyDefinition.defaultDefinition.keyCode
        }
        // A persisted selection may name a model that no longer exists (for
        // example a removed experimental option). `selectedModel` already falls
        // back to the first entry, but leaving the stale ID in AppStorage made
        // the settings list show nothing selected. Rewrite it once instead.
        let persistedModelID = selectedModelID
        if !Self.availableModels.contains(where: { $0.id == persistedModelID }) {
            logWarn(
                "AppState",
                "Persisted model \(persistedModelID) is no longer available; falling back to \(Self.defaultModelID)"
            )
            selectedModelID = Self.defaultModelID
        }
        inputGainDB = AudioGainProcessor.normalizedGain(inputGainDB)
        loadHistory()
        _ = recoveryStore
        refreshRecoveryReferences()
        logInfo("AppState", "Initialized. Model=\(selectedModelID), Language=\(language), Mode=\(hotkeyMode)")
    }

    func setStatus(_ newStatus: AppStatus) {
        if Thread.isMainThread {
            self.status = newStatus
        } else {
            DispatchQueue.main.async { self.status = newStatus }
        }
    }

    func showError(_ message: String) {
        logError("AppState", "Error: \(message)")
        if Thread.isMainThread {
            self.errorMessage = message
        } else {
            DispatchQueue.main.async { self.errorMessage = message }
        }
    }

    func updatePermissionState() {
        permissionState = hasMicPermission && hasAccessibilityPermission ? .ready : .missingPermissions
        logInfo("AppState", "Permission state: \(permissionState.rawValue) [mic=\(hasMicPermission) ax=\(hasAccessibilityPermission)]")
    }

    func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let ax = AXIsProcessTrusted()
        DispatchQueue.main.async {
            self.hasMicPermission = mic
            self.hasAccessibilityPermission = ax
            self.updatePermissionState()
        }
    }

    func addToHistory(_ entry: TranscriptionEntry) {
        let work = { _ = self.insertIntoHistory(entry) }
        if Thread.isMainThread { work() }
        else { DispatchQueue.main.async { work() } }
    }

    /// Adds an entry and reports whether it actually reached the history file.
    /// A voice-command rewrite uses this: it must not replace the user's
    /// selection until the original text is safely on disk.
    func addToHistoryVerified(_ entry: TranscriptionEntry) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        return insertIntoHistory(entry)
    }

    @discardableResult
    private func insertIntoHistory(_ entry: TranscriptionEntry) -> Bool {
        history.insert(entry, at: 0)
        if history.count > maxHistoryCount {
            for item in history.dropFirst(maxHistoryCount) {
                if let id = item.recoveryID,
                   !history.prefix(maxHistoryCount).contains(where: { $0.recoveryID == id }) {
                    recoveryStore?.remove(id)
                }
            }
            history = Array(history.prefix(maxHistoryCount))
        }
        return saveHistory()
    }

    func clearHistory() {
        clearRecoveryAudio()
        history.removeAll()
        saveHistory()
    }

    /// Local usage counts (A-065).  Counts only, stored beside the history.
    lazy var usageStore = UsageStore(
        directory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/typelessmlx", isDirectory: true)
    )

    /// Records one delivered dictation, when counting is switched on.
    func recordUsage(characters: Int) {
        guard collectUsageStatistics else { return }
        usageStore.recordDictation(characters: characters)
    }

    /// Records one press discarded by the minimum press threshold.
    func recordShortPress() {
        guard collectUsageStatistics else { return }
        usageStore.recordShortPress()
    }

    lazy var recoveryStore: RecoveryStore? = {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/typelessmlx/recovery", isDirectory: true)
        do { return try RecoveryStore(directory: url) }
        catch { logError("Recovery", "無法開啟救援資料：\(error)"); return nil }
    }()

    func refreshRecoveryReferences() {
        if !retainFailedAudio { try? recoveryStore?.clear() }
        try? recoveryStore?.cleanup()
        for index in history.indices {
            if let id = history[index].recoveryID, recoveryStore?.url(for: id) == nil {
                history[index].recoveryID = nil
            }
        }
        saveHistory()
    }

    func clearRecoveryAudio() {
        try? recoveryStore?.clear()
        for index in history.indices { history[index].recoveryID = nil }
        saveHistory()
    }

    func updateHistory(_ id: UUID, update: (inout TranscriptionEntry) -> Void) {
        guard let index = history.firstIndex(where: { $0.id == id }) else { return }
        update(&history[index])
        saveHistory()
    }

    func copyHistory(_ id: UUID, original: Bool = false) {
        guard let entry = history.first(where: { $0.id == id }) else { return }
        if TextPaster.shared.copyText(original ? entry.originalText : entry.text) {
            updateHistory(id) { $0.delivery = .copied; $0.phase = .completed }
        } else { showError("安全輸入啟用中，未複製文字") }
    }

    func restoreOriginal(_ id: UUID) {
        updateHistory(id) { entry in
            entry.text = entry.originalText
            entry.delivery = .retained
            entry.phase = .awaitingInput
        }
    }

    private var historyURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/typelessmlx")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    @discardableResult
    private func saveHistory() -> Bool {
        do {
            let data = try JSONEncoder().encode(history)
            try data.write(to: historyURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
            return true
        } catch {
            logError("AppState", "Failed to save history: \(error)")
            return false
        }
    }

    private func loadHistory() {
        do {
            let data = try Data(contentsOf: historyURL)
            history = try JSONDecoder().decode([TranscriptionEntry].self, from: data)
            logInfo("AppState", "Loaded \(history.count) history entries")
        } catch {
            logDebug("AppState", "No history: \(error.localizedDescription)")
        }
    }
}
