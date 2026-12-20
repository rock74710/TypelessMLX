import SwiftUI
import AppKit
import AVFoundation
import ServiceManagement
import TypelessCoreAIHotkeySupport
import TypelessCoreAIWorkflowSupport
import TypelessCoreAITextSupport

extension View {
    /// 設定頁說明文字一律靠左、可換行。
    func settingsNote() -> some View {
        self
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Section footer 一律靠左、可換行，避免 macOS Form 預設置中與截斷。
func sectionFooter(_ text: String) -> some View {
    Text(text)
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
}

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralSettingsTab()
                .environmentObject(appState)
                .tabItem { Label("一般", systemImage: "gear") }
                .tag(0)

            ModelSettingsTab()
                .environmentObject(appState)
                .tabItem { Label("模型", systemImage: "waveform") }
                .tag(1)

            HistorySettingsTab()
                .environmentObject(appState)
                .tabItem { Label("歷史", systemImage: "clock") }
                .tag(2)
        }
        .frame(width: 560, height: 600)
        .padding()
    }
}

// MARK: - General Tab

/// Owns the local event monitor used while the user records a replacement
/// modifier.  It is kept separate from the SwiftUI value view so the monitor
/// token has an explicit lifetime and is always removed on cancellation.
private final class HotkeyCaptureMonitor: ObservableObject {
    private var monitor: Any?
    private var handler: ((NSEvent) -> Bool)?

    func start(handler: @escaping (NSEvent) -> Bool) {
        stop()
        self.handler = handler
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handler?(event) == true ? nil : event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        handler = nil
    }

    deinit {
        stop()
        HotkeyManager.shared.setHotkeyCaptureActive(false)
    }
}

struct GeneralSettingsTab: View {
    @EnvironmentObject var appState: AppState
    @State private var inputDevices: [(name: String, uid: String)] = []
    @StateObject private var hotkeyCaptureMonitor = HotkeyCaptureMonitor()
    @State private var isRecordingHotkey = false
    @State private var hotkeyCaptureMessage: String?
    @State private var hotkeyCaptureMessageIsError = false

    var body: some View {
        Form {
            Section("快捷鍵") {
                HStack {
                    Text("辨識快捷鍵")
                    Spacer()
                    Text(appState.hotkeyDefinition.displayName).foregroundColor(.secondary)
                    Button(isRecordingHotkey ? "等待按鍵…" : "錄製快捷鍵") {
                        if isRecordingHotkey {
                            finishHotkeyCapture(message: "已取消快捷鍵錄製", isError: false)
                        } else {
                            beginHotkeyCapture()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if isRecordingHotkey {
                    Label(
                        "請按一下 Option、Command、Control 或 Shift；按 Esc 取消",
                        systemImage: "record.circle"
                    )
                    .font(.caption)
                    .foregroundColor(.accentColor)
                }

                if let hotkeyCaptureMessage {
                    Text(hotkeyCaptureMessage)
                        .font(.caption)
                        .foregroundColor(hotkeyCaptureMessageIsError ? .red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Picker("模式", selection: $appState.hotkeyMode) {
                    Text("切換模式（按一下開始，再按停止）").tag("toggle")
                    Text("按住模式（按住錄音，放開停止）").tag("hold")
                    Text("雙擊模式（快速按兩下開始，再按兩下停止）").tag("doubleTap")
                }

                if appState.hotkeyMode == "hold" {
                    Slider(value: $appState.hotkeyMinimumPressSeconds, in: 0...1, step: 0.05) {
                        Text("最短按壓時間")
                    }
                    Text("按壓短於 \(appState.hotkeyMinimumPressSeconds, specifier: "%.2f") 秒不開始錄音。設為 0 表示不設門檻。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section("翻譯輸出") {
                Picker("翻譯快捷鍵", selection: $appState.translationHotkeyKeyCode) {
                    Text("停用").tag(HotkeyDefinition.translationDisabledKeyCode)
                    ForEach(availableTranslationHotkeys, id: \.keyCode) { definition in
                        Text(definition.displayName).tag(definition.keyCode)
                    }
                }

                Picker("輸出語言", selection: $appState.outputLanguageRaw) {
                    ForEach(OutputLanguage.allCases, id: \.rawValue) { language in
                        Text(language.displayName).tag(language.rawValue)
                    }
                }
                .onChange(of: appState.outputLanguageRaw) { _ in
                    appState.assignDefaultTranslationHotkeyIfNeeded()
                }

                Picker("翻譯引擎", selection: $appState.translationEngineRaw) {
                    ForEach(TranslationEngineChoice.allCases, id: \.rawValue) { engine in
                        Text(engine.displayName).tag(engine.rawValue)
                    }
                }
                .disabled(!appState.outputLanguage.requiresTranslation)

                Text(appState.translationEngine.detail)
                    .font(.caption).foregroundColor(.secondary).settingsNote()

                if let note = TextTranslator.availabilityNote(
                    for: appState.outputLanguage,
                    engine: appState.translationEngine
                ) {
                    Text(note).font(.caption).foregroundColor(.red).settingsNote()
                        .fixedSize(horizontal: false, vertical: true)
                }

                if appState.translationEngine == .appleTranslation,
                   appState.outputLanguage.requiresTranslation {
                    Button("開啟系統翻譯語言設定") {
                        openTranslationLanguageSettings()
                    }
                    .buttonStyle(.link)
                    Text("系統翻譯需要先下載語言包。缺少語言包時會貼上原文。")
                        .font(.caption).foregroundColor(.secondary).settingsNote()
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("主快捷鍵永遠輸出原文；翻譯快捷鍵輸出上方選擇的語言。")
                    .font(.caption).foregroundColor(.secondary).settingsNote()
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section(header: Text("語音指令"),
                    footer: sectionFooter("先選取文字，再按指令快捷鍵說出要求，例如「改短一點」。改寫未通過檢查、逾時或按 Esc 取消時，完全不會變更文件。原始選取文字會先存入歷史，可按「還原原文」取回。")) {
                Picker("指令快捷鍵", selection: $appState.commandHotkeyKeyCode) {
                    Text("停用").tag(HotkeyDefinition.commandDisabledKeyCode)
                    ForEach(availableCommandHotkeys, id: \.keyCode) { definition in
                        Text(definition.displayName).tag(definition.keyCode)
                    }
                }
                Text("建議使用 Right Control。可用的鍵不含聽寫鍵與翻譯鍵。")
                    .font(.caption).foregroundColor(.secondary).settingsNote()
                if let note = CommandRewriter.availabilityNote() {
                    Text(note).font(.caption).foregroundColor(.red).settingsNote()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("錄音裝置") {
                Picker("輸入裝置", selection: $appState.inputDeviceUID) {
                    Text("系統預設").tag("")
                    ForEach(inputDevices, id: \.uid) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
            }

            Section("輸入增益") {
                Stepper("\(Int(appState.inputGainDB)) dB", value: $appState.inputGainDB, in: -6...12, step: 3)
                    .onChange(of: appState.inputGainDB) { AudioRecorder.shared.setInputGainDB($0) }
                Button("回到 0 dB") { appState.inputGainDB = 0 }
                Text("只調整 App 音訊。下一段音訊生效；削波時請降低增益。")
                    .font(.caption).foregroundColor(.secondary).settingsNote()
            }

            Section("顯示") {
                Toggle("顯示浮動錄音指示器", isOn: $appState.showFloatingOverlay)
                Toggle("開機自動啟動", isOn: $appState.launchAtLogin)
                    .onChange(of: appState.launchAtLogin) { newValue in
                        setLaunchAtLogin(newValue)
                    }
            }

            Section("權限狀態") {
                HStack {
                    Text("麥克風")
                    Spacer()
                    PermissionBadge(granted: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
                }
                HStack {
                    Text("輔助使用（Accessibility）")
                    Spacer()
                    PermissionBadge(granted: AXIsProcessTrusted())
                }
                if !appState.hasAccessibilityPermission {
                    Button("開啟輔助使用設定") { TextPaster.openAccessibilitySettings() }
                }
                Button("開啟系統設定") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
                }
                .buttonStyle(.link)
            }

            Section("關於") {
                HStack {
                    Text("版本")
                    Spacer()
                    Text(appVersion).foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            inputDevices = AudioRecorder.availableInputDevices()
        }
        .onDisappear {
            finishHotkeyCapture()
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (build \(build))"
    }

    /// The dictation hotkey is excluded, so one key never means two things.
    private var availableTranslationHotkeys: [HotkeyDefinition] {
        HotkeyDefinition.supportedDefinitions.filter {
            $0.keyCode != appState.hotkeyKeyCode && $0.keyCode != appState.commandHotkeyKeyCode
        }
    }

    private var availableCommandHotkeys: [HotkeyDefinition] {
        HotkeyDefinition.supportedDefinitions.filter {
            $0.keyCode != appState.hotkeyKeyCode && $0.keyCode != appState.translationHotkeyKeyCode
        }
    }

    private func openTranslationLanguageSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Localization-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.general"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
        logWarn("Settings", "Could not open the system translation language settings")
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                logWarn("Settings", "Failed to set launch at login: \(error)")
            }
        }
    }

    private func beginHotkeyCapture() {
        hotkeyCaptureMessage = nil
        hotkeyCaptureMessageIsError = false
        isRecordingHotkey = true
        HotkeyManager.shared.setHotkeyCaptureActive(true)
        hotkeyCaptureMonitor.start { [self] event in
            handleHotkeyCaptureEvent(event)
        }
    }

    @discardableResult
    private func handleHotkeyCaptureEvent(_ event: NSEvent) -> Bool {
        guard isRecordingHotkey else { return false }

        let keyCode = Int(event.keyCode)
        if event.type == .keyDown {
            if keyCode == HotkeyDefinition.escapeKeyCode {
                finishHotkeyCapture(message: "已取消快捷鍵錄製", isError: false)
            } else {
                finishHotkeyCapture(
                    message: HotkeyDefinition.unsupportedKeyMessage(forKeyCode: keyCode),
                    isError: true
                )
            }
            return true
        }

        guard let definition = HotkeyDefinition.definition(forKeyCode: keyCode) else {
            finishHotkeyCapture(
                message: HotkeyDefinition.unsupportedKeyMessage(forKeyCode: keyCode),
                isError: true
            )
            return true
        }

        let modifierState = HotkeyModifierState(
            eventModifierFlagsRawValue: event.modifierFlags.rawValue
        )
        // A flagsChanged event is emitted for both press and release.  Only
        // accept the press transition so a key released after opening the
        // settings window cannot overwrite the current choice.
        guard definition.isKeyDown(for: modifierState) else { return false }

        // The dictation key wins over the other roles, but silently stealing
        // the command key would leave the user wondering where it went.
        guard definition.keyCode != appState.commandHotkeyKeyCode else {
            finishHotkeyCapture(
                message: "此鍵已用於指令快捷鍵，請先變更指令快捷鍵",
                isError: true
            )
            return true
        }

        appState.hotkeyKeyCode = definition.keyCode
        finishHotkeyCapture(
            message: "快捷鍵已設定為 \(definition.displayName)",
            isError: false
        )
        return true
    }

    private func finishHotkeyCapture(message: String? = nil, isError: Bool = false) {
        guard isRecordingHotkey || message != nil else { return }
        hotkeyCaptureMonitor.stop()
        HotkeyManager.shared.setHotkeyCaptureActive(false)
        isRecordingHotkey = false
        if let message {
            hotkeyCaptureMessage = message
            hotkeyCaptureMessageIsError = isError
        }
    }
}

struct PermissionBadge: View {
    let granted: Bool
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundColor(granted ? .green : .red)
            Text(granted ? "已授權" : "未授權")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Model Tab

struct ModelSettingsTab: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var cohereDownload = CohereModelDownload.shared
    @StateObject private var coreAIModelDownload = CoreAIModelDownload.shared
    @State private var dictionaryTerms: String = DictionaryService.shared.rawTerms

    var body: some View {
        Form {
            Section("ASR 模型") {
                Picker("辨識引擎", selection: $appState.selectedModelID) {
                    ForEach(AppState.availableModels) { model in
                        Text(model.description).tag(model.id)
                    }
                }
                .onChange(of: appState.selectedModelID) { _ in
                    guard appState.status == .idle else { return }
                    if appState.selectedModel.modelType == CohereTranscriber.modelType {
                        CoreAITranscriber.shared.stopFastWorker()
                        CohereTranscriber.shared.prewarm()
                    } else {
                        CohereTranscriber.shared.cancel()
                        if appState.selectedModel.modelType == CoreAITranscriber.modelType {
                            CoreAITranscriber.shared.prewarmFastWorker()
                        } else {
                            CoreAITranscriber.shared.stopFastWorker()
                        }
                    }
                }
                if appState.selectedModel.modelType == CohereTranscriber.modelType {
                    #if arch(arm64)
                    Toggle("Cohere 串流辨識（實驗）", isOn: $appState.cohereStreaming)
                    Text("每 240 毫秒送出一段音訊。若串流中斷或連續說話過長，改用完整錄音。")
                        .font(.caption).foregroundColor(.secondary).settingsNote()
                    if cohereDownload.downloading {
                        ProgressView(cohereDownload.message ?? "正在準備模型").controlSize(.small)
                        Button("取消下載") { cohereDownload.cancel() }
                    } else if let problem = cohereDownload.message ?? CohereTranscriber.preparationError {
                        Text(problem).font(.caption).foregroundColor(.secondary).settingsNote()
                        Button("下載並設定 Cohere 2B（權重約 2.57 GB）") { cohereDownload.start() }
                        Text("自動安裝所需的 Python、MLX 和工具，並從 Hugging Face 下載 8-bit 模型。")
                            .font(.caption).foregroundColor(.secondary).settingsNote()
                    } else {
                        Text("本機模型已備妥，使用 OpenCC s2tw 輸出繁體中文。")
                            .font(.caption).foregroundColor(.secondary).settingsNote()
                    }
                    #else
                    Text("Cohere MLX 需要 Apple Silicon")
                    #endif
                }
                if appState.selectedModel.modelType == CoreAITranscriber.modelType {
                    if CoreAITranscriber.supportsPausePreview {
                        Toggle("Breeze 停頓分段預覽（實驗）", isOn: $appState.breezePausePreview)
                            .onChange(of: appState.breezePausePreview) { enabled in
                                if enabled && appState.status == .idle { CoreAITranscriber.shared.prewarmFastWorker() }
                            }
                        Text("停頓約 0.4 秒後辨識前段。暖機時沿用 Apple 預覽，停止後以完整音檔定稿。")
                            .font(.caption).foregroundColor(.secondary).settingsNote()
                    }
                    if CoreAITranscriber.aneAssets != nil {
                        Text("已設定 Breeze ANE 混合辨識（實驗功能）").font(.caption)
                    }
                    if coreAIModelDownload.downloading {
                        if coreAIModelDownload.progress > 0 && coreAIModelDownload.progress < 1 {
                            ProgressView("正在下載模型", value: coreAIModelDownload.progress)
                        } else {
                            ProgressView("正在準備模型檔案")
                        }
                        Button("取消下載") { coreAIModelDownload.cancel() }
                    } else if let error = CoreAITranscriber.preparationError {
                        Text(error).font(.caption).foregroundColor(.secondary).settingsNote()
                        if CoreAITranscriber.availabilityError == nil {
                            Button("下載模型（最多約 5.8 GiB）") { coreAIModelDownload.start() }
                        }
                    } else {
                        Text("模型已就緒").font(.caption).foregroundColor(.secondary).settingsNote()
                    }
                    if let message = coreAIModelDownload.message, !coreAIModelDownload.downloading {
                        Text(message).font(.caption).foregroundColor(.secondary).settingsNote()
                    }
                }
            }

            Section("macOS 語音辨識語言") {
                Picker("辨識語言", selection: $appState.language) {
                    Text("自動偵測").tag("auto")
                    Text("中文（台灣）").tag("zh")
                    Text("英文").tag("en")
                    Text("日文").tag("ja")
                    Text("韓文").tag("ko")
                }
            }

            Section(header: Text("文字後處理"),
                    footer: sectionFooter("標點整理：只接受保留詞彙與數字的結果，需 macOS 26 + Apple Intelligence。\n移除猶豫詞：不需要 Apple Intelligence，所有 macOS 版本皆可使用，僅移除無語義的發音猶豫（呃、嗯、啊），不影響「那個」「就是」等詞彙。")) {
                Toggle("啟用標點整理", isOn: $appState.enableTextRefinement)
                    .onChange(of: appState.enableTextRefinement) { newValue in
                        if newValue, #available(macOS 26, *) {
                            Task { await TextRefiner.shared.warmUp() }
                        }
                    }
                if #available(macOS 26, *) {
                    Toggle("錄音時預先整理首段標點（實驗）", isOn: $appState.previewPunctuation)
                        .disabled(!appState.enableTextRefinement)
                }
                Text("整理超過 10 秒或變更詞彙時，保留整理前文字。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("移除語音猶豫詞（呃、嗯、啊⋯）", isOn: $appState.removeFillers)
                Toggle("中文與英數字之間自動加空格", isOn: $appState.insertCJKLatinSpace)
                Text("只加空格，不改動任何字。片語展開、翻譯輸出與語音指令不套用。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("人工錯詞對照") {
                Toggle("套用已確認的對照", isOn: $appState.enableVocabularyReplacements)
                VocabularyRulesView()
            }

            Section(header: Text("情境感知"),
                    footer: sectionFooter("開啟後，每次聽寫開始時讀取目前輸入欄位中游標前最多 600 字。App 只在本機從這段文字取出候選詞（可能的人名、英文字與識別字、兩到六字的中文詞），交給 macOS 原生語音辨識當提示。原文與候選詞不寫入日誌或歷史，聽寫結束即丟棄。密碼欄位與排除清單中的 App 不讀取。")) {
                Toggle("讀取游標前文字作為辨識提示", isOn: $appState.enableContextAwareness)
                if appState.selectedModel.modelType != "macos" {
                    Text("目前模型不是 macOS 原生語音辨識，此功能不會讀取文字。")
                        .font(.caption).foregroundColor(.secondary).settingsNote()
                }
                Text("排除的 App（一行一個 bundle ID）").font(.caption).foregroundColor(.secondary).settingsNote()
                TextEditor(text: $appState.contextExcludedBundleIDsRaw)
                    .font(.body.monospaced())
                    .frame(height: 80)
                Button("還原預設排除清單") {
                    appState.contextExcludedBundleIDsRaw =
                        ContextPrivacyPolicy.defaultExcludedBundleIDs.joined(separator: "\n")
                }
            }

            Section(header: Text("片語展開"),
                    footer: sectionFooter("說出觸發詞，貼上預存的整段文字，例如說「我的信箱」輸出完整地址。展開的文字會逐字保留換行與網址，不送標點整理。翻譯快捷鍵不展開片語。")) {
                Toggle("啟用片語展開", isOn: $appState.enableSnippets)
                SnippetsView()
            }

            Section(header: Text("自訂詞典"),
                    footer: sectionFooter("一行一個詞，macOS 原生語音辨識可使用這些詞作為辨識提示，最多 40 個詞，每詞最多 80 字元。")) {
                TextEditor(text: $dictionaryTerms)
                    .font(.body.monospaced())
                    .frame(height: 80)
                    .overlay(alignment: .topLeading) {
                        if dictionaryTerms.isEmpty {
                            Text("例：TypelessCoreAI\nBreeze-ASR")
                                .foregroundColor(.secondary.opacity(0.6))
                                .font(.body.monospaced())
                                .padding(.top, 8)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: dictionaryTerms) { newValue in
                        DictionaryService.shared.rawTerms = newValue
                    }
            }

        }
        .formStyle(.grouped)
    }
}

// MARK: - History Tab

struct HistorySettingsTab: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Form {
            Section {
                Stepper("保留 \(appState.maxHistoryCount) 筆記錄",
                        value: $appState.maxHistoryCount, in: 10...200, step: 10)
                Toggle("保存辨識失敗的錄音", isOn: $appState.retainFailedAudio)
                Text("只存在本機。上限 24 小時、10 筆或 200 MB。關閉會立即清除。")
                    .font(.caption).foregroundColor(.secondary).settingsNote()
                Button("立即清除救援錄音", role: .destructive) { appState.clearRecoveryAudio() }
                Button("清除所有歷史", role: .destructive) {
                    appState.clearHistory()
                }
            }

            UsageStatisticsView().environmentObject(appState)

            Section("最近辨識") {
                if appState.history.isEmpty {
                    Text("尚無辨識記錄").foregroundColor(.secondary)
                } else {
                    ForEach(appState.history.prefix(20)) { entry in
                        HistoryEntryView(entry: entry).environmentObject(appState)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}


/// Daily dictation counts as a heat map (A-065).
///
/// Only counts are shown, because only counts are stored.  The grid is 12
/// weeks wide, newest column on the right.
private struct UsageStatisticsView: View {
    @EnvironmentObject var appState: AppState
    @State private var refreshToken = 0

    private let weeks = 12

    private var days: [UsageDay] {
        _ = refreshToken
        return appState.usageStore.recentDays(weeks * 7)
    }

    var body: some View {
        Section(header: Text("使用統計"),
                footer: sectionFooter("只記錄每日的聽寫次數、字數，以及被最短按壓門檻擋下的次數。辨識出來的文字不會寫入這份統計，資料保留 365 天，不離開這台 Mac。")) {
            Toggle("記錄本機使用次數", isOn: $appState.collectUsageStatistics)

            let month = appState.usageStore.monthTotal()
            Text("本月：聽寫 \(month.dictations) 次、\(month.characters) 字，門檻擋下 \(month.shortPresses) 次誤觸")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            heatmap
                .frame(maxWidth: .infinity, alignment: .leading)

            if let busiest = appState.usageStore.statistics.busiestDay, busiest.dictations > 0 {
                Text("最常用的一天：\(busiest.day)，\(busiest.dictations) 次")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button("清除使用統計", role: .destructive) {
                let cleared = appState.usageStore.clear()
                refreshToken += 1
                if !cleared { appState.showError("使用統計檔無法刪除，數字下次啟動會回來。") }
            }
        }
    }

    private var heatmap: some View {
        let grid = days
        let busiest = max(grid.map(\.dictations).max() ?? 0, 1)
        return HStack(alignment: .top, spacing: 3) {
            ForEach(0..<weeks, id: \.self) { week in
                VStack(spacing: 3) {
                    ForEach(0..<7, id: \.self) { weekday in
                        let index = week * 7 + weekday
                        cell(index < grid.count ? grid[index] : nil, busiest: busiest)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func cell(_ day: UsageDay?, busiest: Int) -> some View {
        let count = day?.dictations ?? 0
        let share = Double(count) / Double(busiest)
        return RoundedRectangle(cornerRadius: 2)
            .fill(count == 0 ? Color.secondary.opacity(0.15)
                             : Color.accentColor.opacity(0.25 + 0.75 * share))
            .frame(width: 11, height: 11)
            .help(day.map { "\($0.day)：\($0.dictations) 次、\($0.characters) 字" } ?? "")
    }
}

private struct HistoryEntryView: View {
    @EnvironmentObject var appState: AppState
    let entry: TranscriptionEntry
    @State private var editingRule = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.text.isEmpty ? (entry.failureReason ?? "未取得文字") : entry.text)
                .lineLimit(3).textSelection(.enabled)
            Text(entry.delivery.description).font(.caption).foregroundColor(.secondary).settingsNote()
            if let reason = entry.failureReason { Text(reason).font(.caption).foregroundColor(.orange) }
            HStack {
                Text(entry.timestamp, style: .relative)
                Text("• \(String(format: "%.1fs", entry.duration)) • \(entry.model)")
                if let gain = entry.gainDB { Text("• \(Int(gain)) dB") }
            }.font(.caption).foregroundColor(.secondary).settingsNote()
            if entry.isCommand, !entry.originalText.isEmpty {
                Text("指令模式原文").font(.caption).foregroundColor(.secondary).settingsNote()
            }
            HStack {
                if !entry.text.isEmpty {
                    Button("複製") { appState.copyHistory(entry.id) }
                    Button("複製原文") { appState.copyHistory(entry.id, original: true) }
                    Button("還原原文") { appState.restoreOriginal(entry.id) }
                    // A rewritten selection is not an ASR mistake, so the
                    // correction editor does not apply to it.
                    if !entry.isCommand {
                        Button("建立錯詞對照") { editingRule = true }
                    }
                }
                if let recovery = entry.recoveryID, appState.recoveryStore?.url(for: recovery) != nil {
                    Button("重試錄音") { HotkeyManager.shared.retryHistory(entry) }
                        .disabled(appState.status != .idle)
                }
            }.controlSize(.small)
            if !entry.originalText.isEmpty {
                DisclosureGroup("原文與整理結果") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("原文：" + entry.originalText)
                        if let text = entry.substitutedText { Text("詞彙替換：" + text) }
                        if let text = entry.refinedText { Text("標點整理：" + text) }
                    }.textSelection(.enabled).font(.caption)
                }
            }
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $editingRule) { VocabularyRuleEditor(source: entry) }
    }
}

private struct VocabularyRulesView: View {
    @State private var rules = DictionaryService.shared.correctionRules
    @State private var canUndo = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if rules.isEmpty { Text("從歷史按「建立錯詞對照」新增。") .font(.caption).foregroundColor(.secondary) }
            ForEach(rules) { rule in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Toggle(rule.wrong + " → " + rule.right, isOn: Binding(
                            get: { rules.first(where: { $0.id == rule.id })?.isEnabled ?? false },
                            set: { value in
                                _ = DictionaryService.shared.setReplacementEnabled(id: rule.id, enabled: value)
                                refresh()
                            }
                        ))
                        Button("刪除", role: .destructive) {
                            _ = DictionaryService.shared.deleteReplacement(id: rule.id)
                            canUndo = true
                            refresh()
                        }.controlSize(.small)
                    }
                    Text("來源歷史：" + rule.sourceHistoryID.uuidString.prefix(8))
                        .font(.caption).foregroundColor(.secondary).settingsNote()
                }
            }
            Button("撤銷上次刪除") {
                _ = DictionaryService.shared.undoLastReplacementDeletion()
                refresh()
            }
            .disabled(!canUndo)
            Text("英文比對不分大小寫。中文只套用已確認的對照。每段原文只替換一次。")
                .font(.caption).foregroundColor(.secondary).settingsNote()
        }
        .onAppear { refresh(); canUndo = true }
    }
    private func refresh() { rules = DictionaryService.shared.correctionRules }
}

private struct VocabularyRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    let source: TranscriptionEntry
    @State private var wrong = ""
    @State private var right = ""
    @State private var confirmed = false
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("建立錯詞對照").font(.headline)
            Text(source.originalText).lineLimit(5).textSelection(.enabled)
            TextField("辨識錯詞", text: $wrong)
            TextField("正確詞彙", text: $right)
            Toggle("我已確認詞彙及中文套用位置", isOn: $confirmed)
            Text("中文會比對所有符合片段。請確認這組對照不會改錯其他詞。")
                .font(.caption).foregroundColor(.secondary).settingsNote()
            if let error { Text(error).foregroundColor(.red).font(.caption) }
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Button("儲存") {
                    guard DictionaryService.shared.addReplacement(wrong: wrong, right: right,
                        sourceHistoryID: source.id, chineseBoundaryConfirmed: confirmed) != nil else {
                        error = "請輸入有效詞彙，並確認中文套用位置。"
                        return
                    }
                    dismiss()
                }.disabled(!confirmed)
            }
        }.padding(20).frame(width: 440)
    }
}

// MARK: - Snippets (A-053)

private struct SnippetsView: View {
    @State private var snippets = SnippetService.shared.snippets
    @State private var editing: SnippetDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if SnippetService.shared.hasUnreadableData {
                Text("已儲存的片語無法讀取，本次啟動不展開片語。原始資料已保留，請回報後再新增。")
                    .font(.caption).foregroundColor(.red).settingsNote()
            }
            if snippets.isEmpty {
                Text("還沒有片語。按「新增片語」開始。").font(.caption).foregroundColor(.secondary).settingsNote()
            }
            ForEach(snippets) { snippet in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Toggle(snippet.trigger, isOn: Binding(
                            get: { snippets.first(where: { $0.id == snippet.id })?.isEnabled ?? false },
                            set: { value in
                                _ = SnippetService.shared.setEnabled(id: snippet.id, isEnabled: value)
                                refresh()
                            }
                        ))
                        Button("編輯") { editing = SnippetDraft(snippet) }.controlSize(.small)
                        Button("刪除", role: .destructive) {
                            _ = SnippetService.shared.delete(id: snippet.id)
                            refresh()
                        }.controlSize(.small)
                    }
                    Text(snippet.expansion)
                        .font(.caption).foregroundColor(.secondary).settingsNote()
                        .lineLimit(3).textSelection(.enabled)
                }
            }
            Button("新增片語") { editing = SnippetDraft() }
        }
        .onAppear { refresh() }
        .sheet(item: $editing) { draft in
            SnippetEditor(draft: draft) { refresh() }
        }
    }

    private func refresh() { snippets = SnippetService.shared.snippets }
}

/// One snippet being added or edited.  A new draft carries no stored ID.
private struct SnippetDraft: Identifiable {
    let id: UUID
    let existingID: UUID?
    var trigger: String
    var expansion: String
    var chineseBoundaryConfirmed: Bool

    init() {
        id = UUID()
        existingID = nil
        trigger = ""
        expansion = ""
        chineseBoundaryConfirmed = false
    }

    init(_ snippet: Snippet) {
        id = snippet.id
        existingID = snippet.id
        trigger = snippet.trigger
        expansion = snippet.expansion
        chineseBoundaryConfirmed = snippet.chineseBoundaryConfirmed
    }
}

private struct SnippetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: SnippetDraft
    let onSaved: () -> Void
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.existingID == nil ? "新增片語" : "編輯片語").font(.headline)
            TextField("觸發詞（例：我的信箱）", text: $draft.trigger)
            Text("展開文字").font(.caption).foregroundColor(.secondary).settingsNote()
            TextEditor(text: $draft.expansion)
                .font(.body.monospaced())
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))
            Toggle("允許中文觸發詞在句中展開", isOn: $draft.chineseBoundaryConfirmed)
            Text("整句只有觸發詞時一定會展開。勾選後，中文觸發詞出現在句子中間也會展開，請先確認不會改到其他詞。")
                .font(.caption).foregroundColor(.secondary).settingsNote()
            if let error { Text(error).foregroundColor(.red).font(.caption) }
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Button("儲存") { save() }
            }
        }.padding(20).frame(width: 440)
    }

    private func save() {
        if let existingID = draft.existingID {
            let snippet = Snippet(
                id: existingID,
                trigger: draft.trigger,
                expansion: draft.expansion,
                isEnabled: SnippetService.shared.snippets.first { $0.id == existingID }?.isEnabled ?? true,
                chineseBoundaryConfirmed: draft.chineseBoundaryConfirmed
            )
            if let failure = SnippetService.shared.update(snippet) {
                error = failure.message
                return
            }
        } else {
            let result = SnippetService.shared.add(
                trigger: draft.trigger,
                expansion: draft.expansion,
                chineseBoundaryConfirmed: draft.chineseBoundaryConfirmed
            )
            if case .failure(let failure) = result {
                error = failure.message
                return
            }
        }
        onSaved()
        dismiss()
    }
}
