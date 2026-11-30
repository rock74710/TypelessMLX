# TypelessCoreAI

macOS 選單列語音聽寫 App，支援 macOS 原生語音辨識與 Breeze-ASR-25 Core AI。

## 工作流程啟動

- 工作階段開始時，面對擁有者的主持端必須透過支援的 skill 探索機制載入並遵循 agentflow skill，並尊重擁有者明確的停用指示。若無法取得，請回報；不要猜測路徑，也不要自行安裝。委派的代理人只依指派內容工作，不啟動 agentflow。

- 本專案所有代理人與審查者在工作或審查前，先讀取 agentflow 的 `references/project-rules.md`（來自解析到的 skill 或主持端提供的原文），再讀取 `.agentflow/rules.md`（若存在）。基準規則無法取得時，延後共用紀錄的寫入與不變式／審查認可，回報落差並繼續獨立的已授權工作。讀取規則本身不等於啟動 agentflow。

## 架構

```
按快捷鍵 (Right Option) → HotkeyManager (NSEvent.flagsChanged)
    → AudioRecorder (AVAudioEngine, native format WAV)
    → RecordingOverlay (浮動 NSPanel, 底部中央)
    → SpeechStreamer 或 CoreAITranscriber
    → TextPaster (NSPasteboard + CGEvent Cmd+V)
    → 文字打入當前視窗
```

## 快速開始

```bash
# 1. 編譯
swift build -c release

# 2. 建立 app bundle 並安裝
./build-app.sh --install

```

## 專案結構

```
TypelessMLX/
  Sources/
    TypelessCoreAIApp.swift      # @main, AppDelegate, 選單列 App
    AppState.swift            # 狀態管理, 設定持久化 (AppStorage)
    HotkeyManager.swift       # NSEvent.flagsChanged 快捷鍵監聽
    AudioRecorder.swift       # AVAudioEngine 錄音
    TextPaster.swift          # NSPasteboard + CGEvent Cmd+V
    RecordingOverlay.swift    # 浮動 NSPanel 指示器 (底部中央)
    StatusBarController.swift # 選單列圖示與選單
    SettingsView.swift        # SwiftUI 偏好設定視窗
    Logger.swift              # 日誌 (~/.Library/Logs/TypelessCoreAI/)
  Info.plist                  # LSUIElement=YES
  TypelessMLX.entitlements    # 麥克風 + AppleEvents

```

## 模型

- macOS 原生語音辨識為預設。
- Breeze-ASR-25 Core AI 需要 Apple Silicon、macOS 27 與本機 .aimodel 檔案。

## 權限需求

- **輔助使用**：CGEvent 貼上文字
- **麥克風**：AVAudioEngine 錄音
- **語音辨識**：macOS 原生辨識與錄音即時預覽

## 參考專案

- **WhisperType**: `../WhisperType` (AudioRecorder, TextPaster, HotkeyManager 架構)
- **Speak2**: `../speak2` (LiveTranscriptionPanel 浮動面板 UI)

## Workflow for GPT-6.2 Sol

1. Read the applicable project instructions before changing files. Check the worktree status when the project uses Git.
2. Read the files relevant to the request. Preserve existing user edits.
3. Make the smallest change that meets the request. Use reasonable, reversible assumptions.
4. Run the applicable project checks for the changed behavior. For documentation, check paths, commands, and formatting.
5. Report the result, checks run, and any work that remains.

Prefix shell commands with `rtk`. Use `rtk proxy <command>` for unfiltered output.
