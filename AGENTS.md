# TypelessMLX

仿 Spokenly 的 macOS 語音聽寫 App，使用 MLX Whisper 模型（Breeze-ASR-25 預設）。

## 工作流程啟動

- 工作階段開始時，面對擁有者的主持端必須透過支援的 skill 探索機制載入並遵循 agentflow skill，並尊重擁有者明確的停用指示。若無法取得，請回報；不要猜測路徑，也不要自行安裝。委派的代理人只依指派內容工作，不啟動 agentflow。

- 本專案所有代理人與審查者在工作或審查前，先讀取 agentflow 的 `references/project-rules.md`（來自解析到的 skill 或主持端提供的原文），再讀取 `.agentflow/rules.md`（若存在）。基準規則無法取得時，延後共用紀錄的寫入與不變式／審查認可，回報落差並繼續獨立的已授權工作。讀取規則本身不等於啟動 agentflow。

## 架構

```
按快捷鍵 (Right Option) → HotkeyManager (NSEvent.flagsChanged)
    → AudioRecorder (AVAudioEngine, native format WAV)
    → RecordingOverlay (浮動 NSPanel, 底部中央)
    → WhisperBridge (stdin/stdout JSON-RPC → Python subprocess)
    → transcribe_server.py (mlx_whisper.transcribe)
    → TextPaster (NSPasteboard + CGEvent Cmd+V)
    → 文字打入當前視窗
```

## 快速開始

```bash
# 1. 編譯
swift build -c release

# 2. 建立 app bundle 並安裝
./build-app.sh --install

# 3. 首次啟動後在設定視窗點「開始安裝」
#    - 建立 Python venv (~/.local/share/typelessmlx/venv/)
#    - 下載並轉換 Breeze-ASR-25 (~3GB, ~10-20 min)
```

## 專案結構

```
TypelessMLX/
  Sources/
    TypelessMLXApp.swift      # @main, AppDelegate, 選單列 App
    AppState.swift            # 狀態管理, 設定持久化 (AppStorage)
    HotkeyManager.swift       # NSEvent.flagsChanged 快捷鍵監聽
    AudioRecorder.swift       # AVAudioEngine 錄音
    WhisperBridge.swift       # Python subprocess JSON-RPC 管理
    TextPaster.swift          # NSPasteboard + CGEvent Cmd+V
    RecordingOverlay.swift    # 浮動 NSPanel 指示器 (底部中央)
    StatusBarController.swift # 選單列圖示與選單
    SettingsView.swift        # SwiftUI 偏好設定視窗
    SetupWindowController.swift # 首次設定 (venv + Breeze 轉換)
    Logger.swift              # 日誌 (~/.Library/Logs/TypelessMLX/)
  Info.plist                  # LSUIElement=YES
  TypelessMLX.entitlements    # 麥克風 + AppleEvents

backend/
  transcribe_server.py        # 持久化 JSON-RPC Python server
  convert.py                  # Whisper → MLX 格式轉換
  requirements.txt            # mlx-whisper, numpy, soundfile
```

## 模型

| 模型 | 路徑/Repo | 說明 |
|------|---------|------|
| breeze-asr-25 | `~/.local/share/typelessmlx/models/breeze-asr-25-mlx` | 預設，台灣中文優化 |
| whisper-large-v3 | `mlx-community/whisper-large-v3-mlx` | 多語言最高精度 |
| whisper-medium | `mlx-community/whisper-medium-mlx` | 多語言中等 |
| whisper-small | `mlx-community/whisper-small-mlx` | 多語言最快 |

## 權限需求

- **輔助使用**：CGEvent 貼上文字
- **麥克風**：AVAudioEngine 錄音
- **無沙盒**：執行 Python subprocess

## 參考專案

- **WhisperType**: `../WhisperType` (AudioRecorder, TextPaster, HotkeyManager 架構)
- **Speak2**: `../speak2` (LiveTranscriptionPanel 浮動面板 UI)
