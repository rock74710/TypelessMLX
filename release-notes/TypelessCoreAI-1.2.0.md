# TypelessCoreAI 1.2.0 Release Notes

發行日期：2026-12-13
Build：7

## 重點更新

### 新增 Cohere Transcribe 2B MLX 聽寫模型

- 「偏好設定 → 模型」新增第三個聽寫模型：**Cohere Transcribe 2B MLX（8-bit，繁體中文）**。
- 模型在兩次聽寫之間常駐記憶體，省去每次重新載入的時間。
- 辨識結果以 OpenCC s2tw 轉為繁體中文。
- 需要 Apple Silicon 與本機 Python 環境。先安裝 [uv](https://docs.astral.sh/uv/)，再執行 `./scripts/setup-cohere.sh`。
- 環境或權重缺漏時，設定頁會提示先執行該腳本，不會中斷其他模型。

### Breeze-ASR-25 Core AI

- 模型設定頁可直接下載 Breeze Core AI 資產，並回報缺漏的檔案。
- 解碼重用 encoder 輸出，短句聽寫改用常駐 GPU worker，縮短等待時間。
- 支援較長的錄音，不再於中途截斷。

### 修正

- 修正重複的 App bundle 複本造成輔助使用授權失效。
- 修正 LINE 等視窗偶發貼不上聽寫結果的問題。

## 安裝

1. 開啟 `TypelessCoreAI-1.2.0.dmg`。
2. 將 `TypelessCoreAI.app` 拖入「應用程式」。
3. 首次啟動時依提示授權麥克風、語音辨識、輔助使用與輸入監控。
4. 如使用 Breeze Core AI，請在「偏好設定 → 模型」按「下載模型」。
5. 如使用 Cohere Transcribe 2B，請先執行 `./scripts/setup-cohere.sh`。

## 系統需求

- macOS 13 或更新版本。
- macOS 26 以上才會使用新的 Apple Speech API 與 Apple Intelligence 文字修正；較舊系統使用相容模式。
- Breeze-ASR-25 Core AI 需要 Apple Silicon 與 macOS 27 以上。
- Cohere Transcribe 2B MLX 需要 Apple Silicon。

## 已知限制

- DMG 未經 Apple notarization。首次開啟時請按住 Control 點選 App，再選「打開」。
- macOS 可能在 App 重建或替換後要求重新授權輔助使用或輸入監控。
- 快捷鍵僅支援單一修飾鍵，不支援多鍵組合。
