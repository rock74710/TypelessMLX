# Changelog

## [Unreleased]

## [1.6.0] - 2026-12-20

### 新增
- **最短按壓門檻**：按住模式下，短於設定時間（預設 0.2 秒）的按壓不開始錄音，輕碰快捷鍵不再啟動麥克風或指示器。
- **雙擊模式**：快速按兩下快捷鍵開始錄音，再按兩下停止。
- **中文與英數字之間自動加空格**：預設關閉。只加空格，不改動任何字；片語展開、翻譯輸出與語音指令不套用。
- **本機使用統計**：偏好設定的「歷史」頁顯示每日聽寫次數熱力圖、本月合計，以及被按壓門檻擋下的誤觸次數。只存數字與日期，不存辨識出來的文字，保留 365 天，可隨時關閉或清除。

### 修正
- 偏好設定的說明文字一律靠左對齊並完整換行，不再置中或截成一行。

- [發行說明](release-notes/TypelessCoreAI-1.6.0.md)

## [1.5.0] - 2026-12-19

### 新增
- **片語展開**：說出觸發詞即貼上預存的整段文字，可在「偏好設定 → 模型」管理。預設沒有任何片語。
- **情境感知**：開啟後，macOS 原生辨識會收到游標前文字抽出的候選詞，提高人名與專有名詞的準確度。預設關閉，並內建密碼管理程式的排除清單。
- **語音指令模式**：設定指令快捷鍵後，選取文字再說出要求即可改寫選取內容。預設停用。

### 改善
- 發布用的 App、套件內的 Breeze 助手與 DMG 改以強化執行階段與安全時間戳記簽署。
- `build-app.sh` 新增 `--notarize`，供日後申請 Apple 公證使用。
- `scripts/test-upgrade.sh` 補上先前遺漏的 `TypelessCoreAITranslationTests`。
- [發行說明](release-notes/TypelessCoreAI-1.5.0.md)

## [1.4.0] - 2026-12-18

- 新增日文與英文翻譯輸出。辨識快捷鍵維持原文；翻譯由可選的第二個修飾鍵負責。
- 翻譯引擎可選 Apple 系統翻譯或 Apple Intelligence (AFM)。語言與引擎可從選單列與偏好設定切換。
- 翻譯失敗、逾時或語言包未安裝時貼上原文並顯示原因。譯文不送標點整理。
- [發行說明](release-notes/TypelessCoreAI-1.4.0.md)

## [1.3.0] - 2026-12-18

- 新增 Cohere 2B 一鍵安裝、權重驗證、取消及重試。
- 新增 Cohere 串流辨識、Breeze 停頓分段預覽和 AFM 首段標點試算。三項實驗功能預設關閉。
- [發行說明與速度比較](release-notes/TypelessCoreAI-1.3.0.md)

## [1.2.0] - 2026-12-13

### 新增
- **Cohere Transcribe 2B MLX（8-bit）聽寫模型**：在「偏好設定 → 模型」可選第三個聽寫模型，輸出經 OpenCC s2tw 轉為繁體中文
  - 模型在兩次聽寫之間常駐記憶體，省去每次重新載入的時間
  - 以 `scripts/setup-cohere.sh` 安裝 Python 環境與 8-bit 權重；未備妥時設定頁會顯示待辦提示
  - 需要 Apple Silicon；其他架構會直接提示不支援
- **Core AI 模型下載強化**：模型設定頁可直接取得 Breeze Core AI 資產，並回報缺漏的檔案

### 改善
- Breeze Core AI 解碼重用 encoder 輸出，短句聽寫改用常駐 GPU worker，縮短等待時間
- 支援較長的 Breeze Core AI 錄音，不再於中途截斷

### 修正
- 修正重複的 App bundle 複本造成輔助使用授權失效
- 修正 LINE 等視窗偶發貼不上聽寫結果的問題

### 移除
- 移除殘留的 Qwen 實驗字樣與測試用模型快取

## [1.0.3] - 2026-08-21

### 新增
- **可自訂聽寫快捷鍵**：可在「偏好設定 → 一般 → 快捷鍵」錄製 Left／Right Option、Command、Control 或 Shift；變更立即生效並保留至下次啟動
- **快捷鍵安全錄製**：錄製期間暫停聽寫觸發，支援 Escape 取消，並拒絕 Caps Lock、一般按鍵及未知 key code
- **macOS 原生語音辨識雙模式**：macOS 26+ 在精確 locale、系統能力與 Speech asset 都符合時優先使用 `SpeechAnalyzer`／`SpeechTranscriber`；不支援時自動回退 `SFSpeechRecognizer` 相容模式
- **快速／高精度路由說明**：原生 macOS 語音辨識維持快速免模型模式，Breeze-ASR-25 維持台灣中英高精度 MLX 模式；Breeze、Qwen 與 Whisper 路徑不變
- **離線 backend policy 測試**：加入精確 BCP-47 locale 比對、contextual glossary 正規化與 modern/legacy fallback 的 executable tests
- **自動標點符號**：語音辨識結果現在會自動加上逗號、句號、問號等標點符號
  - Whisper 模型透過 initial prompt 引導輸出帶標點文字
  - macOS 26+ 可啟用「文字修正」進一步精煉標點（設定 > 文字修正）
- **待機節能**：App 閒置 15 分鐘後自動關閉 AI 模型，節省 GPU/ANE 記憶體
  - 下次使用快捷鍵時自動重新載入（約 5-10 秒）
  - 載入期間 overlay 顯示「⏳ 載入模型中...」

### 改善
- 設定頁與選單列共用相同快捷鍵名稱，無效的舊設定會安全回退為 Right Option
- **Breeze 預設 artifact**：Breeze 維持 `breeze-asr-25` model ID，優先使用本機 affine 8-bit artifact（group size 64）；缺少時依序回退既有 FP16 local artifact 與 `schsu/breeze-asr-25-mlx` HF repo，既有使用者不需重新下載。
- 文字修正（TextRefiner）預設開啟（需 macOS 26+）
- 若 Whisper 已輸出帶標點文字，自動跳過 TextRefiner 以節省時間
