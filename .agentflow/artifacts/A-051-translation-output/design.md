# A-051 翻譯輸出（日文／英文）與語言切換

## 概觀（心智模型）

目前的流程是「錄音 → 辨識 → 詞彙替換／標點整理 → 貼上」。本次在「貼上」之前插入一個**可選的翻譯步驟**。

使用者用兩個方式決定要不要翻譯：

1. **輸出語言**是一個全域狀態（原文／日文／英文），可從選單列與偏好設定切換，錄音指示器顯示目前狀態。
2. **翻譯熱鍵**是第二個修飾鍵。主熱鍵永遠輸出原文；翻譯熱鍵輸出「輸出語言」指定的語言。

翻譯引擎由使用者選：**Apple 系統翻譯**（Translation framework）或 **AFM**（Foundation Models）。

## 原始 Ask 與授權

- A-050：請提出啟用翻譯與切換語言的方案。
- A-051（授權本次實作）：「B+C 方案，然後讓使用者選要用 apple translate 還是用 AFM」。
  - B = 選單列快速切換 + 指示器顯示目前語言。
  - C = 第二個熱鍵當翻譯鍵。

## 保留的需求與排除項

保留：

- 主熱鍵行為與延遲不變。
- 翻譯失敗絕不吞字。
- 翻譯與引擎選擇都可從選單列與偏好設定操作。

排除（本次不做）：

- A-050 的 D、E、F 方案（錄音中加修飾鍵、連按循環、錄完再選）。
- 日文／英文語音辨識（來源語言仍由現有 ASR 設定決定）。
- 語言包的 App 內下載 UI（Translation framework 僅在 SwiftUI `translationTask` 提供下載請求；本次改為導向系統設定）。

## 既有程式脈絡

| 路徑 | 目前職責 |
| --- | --- |
| `TypelessMLX/Sources/HotkeyManager.swift` | `handleFlagsChanged` 只比對單一 `definition.keyCode`；`processText` 做替換與標點整理；`deliver` 寫歷史並貼上 |
| `TypelessMLX/HotkeySupport/HotkeyDefinition.swift` | 八組單修飾鍵對照與 `sanitizedDefinition` |
| `TypelessMLX/Sources/AppState.swift` | `@AppStorage` 設定與 `availableModels` |
| `TypelessMLX/Sources/StatusBarController.swift` | 以 `NSMenuItem` 手動組選單 |
| `TypelessMLX/Sources/SettingsView.swift` | 三個分頁（一般／模型／歷史） |
| `TypelessMLX/Sources/RecordingOverlay.swift` | `show(text:isRecording:)` 顯示狀態字串 |
| `TypelessMLX/Sources/TextRefiner.swift` | AFM 標點整理，含逾時與輸出驗證 |
| `TypelessMLX/TextSupport/` | 純邏輯模組，供測試目標引用 |

## 技術可行性（已查證）

查 SDK `Translation.framework` 介面（`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`）確認：

- `TranslationSession(installedSource:target:)` 自 macOS 26 起可用，**不需要 SwiftUI view**。
- `prepareTranslation()`、`isReady`、`canRequestDownloads` 可判斷語言包狀態。
- 缺語言包時丟 `TranslationError.notInstalled`。
- `translate(_:)` 回傳 `Response.targetText`。

因此 Apple 翻譯可在 `HotkeyManager` 的既有 async 流程中直接呼叫。連結方式比照 FoundationModels，使用 `-weak_framework Translation`。

## 方法與路徑

### 新增（純邏輯，可測）

- `TypelessMLX/TextSupport/OutputLanguage.swift`
  - `public enum OutputLanguage: String { case source, japanese, english }`
  - `displayName`（原文／日文／英文）、`shortBadge`（原／日／英）、`localeLanguageCode`（`ja` / `en`）、`requiresTranslation`。
  - `static func from(rawValue:)` 對未知值回退 `.source`。
- `TypelessMLX/TextSupport/TranslationEngineChoice.swift`
  - `public enum TranslationEngineChoice: String { case appleTranslation, foundationModels }`，含 `displayName` 與未知值回退。
- `TypelessMLX/TextSupport/TranslationResultValidator.swift`
  - `public struct TranslationOutcome { inputText, text, wasTranslated, failure }`
  - `public enum TranslationFailure { unavailable, notInstalled, timeout, emptyOutput, rejectedOutput, failed }`
  - 驗證規則：去除前後空白與包圍引號／程式碼圍籬；拒絕空字串；拒絕與輸入完全相同（代表模型未翻譯）；拒絕長度比例超出 `0.2…6.0` 區間；拒絕含有提示詞殘留標記（`以下是`、`Translate the`、`````）。
- `TypelessMLX/HotkeySupport/HotkeyDefinition.swift`（擴充同檔）
  - `public static let translationDisabledKeyCode = 0`
  - `public static func sanitizedTranslationKeyCode(_ keyCode: Int, primaryKeyCode: Int) -> Int`：不支援的鍵碼或與主熱鍵相同時回傳 `translationDisabledKeyCode`。
- `TypelessMLX/Sources/TextTranslator.swift`
  - `actor TextTranslator`，`func translate(_ text: String, to: OutputLanguage, engine: TranslationEngineChoice, timeoutNanoseconds:) async -> TranslationOutcome`。
  - Apple 路徑：macOS 26+ 建立並快取 `TranslationSession`（依 target 快取），先 `prepareTranslation()`；`notInstalled` 回報對應 failure。
  - AFM 路徑：重用 `LanguageModelSession`，提示詞要求只輸出譯文；輸出送 `TranslationResultValidator`。
  - 兩者共用 `AsyncTimeout` 式逾時（預設 15 秒），逾時回傳原文。
  - macOS 26 以下或框架不可用 → `.unavailable`，回傳原文。
- `TypelessMLX/Tests/Translation/main.swift` + Package 測試目標 `TypelessCoreAITranslationTests`。

### 修改

- `AppState.swift`：新增 `@AppStorage("outputLanguage")`（預設 `source`）、`@AppStorage("translationEngine")`（預設 `appleTranslation`）、`@AppStorage("translationHotkeyKeyCode")`（預設 `0` = 停用，`didSet` 以 `sanitizedTranslationKeyCode` 淨化）；計算屬性 `outputLanguage`、`translationEngine`、`translationHotkeyDefinition`。主熱鍵 `hotkeyKeyCode` 的 `didSet` 需在衝突時把翻譯熱鍵清為停用。
- `HotkeyManager.swift`
  - `handleFlagsChanged`：比對主熱鍵與翻譯熱鍵兩個鍵碼，解析成 `HotkeyRole`（`.dictation` / `.translation`）；按鍵去抖狀態改為記錄「目前作用中的角色與鍵碼」，錄音進行中忽略另一個角色的按鍵。
  - `startRecording(role:)`：設定 `taskOutputLanguage`（`.dictation` → `.source`；`.translation` → `appState.outputLanguage`，若為 `.source` 則維持原文）。
  - `showOverlay` 文字前綴語言標記（例：`中→日 · 錄音中`）。
  - `processText`：`taskOutputLanguage.requiresTranslation` 為真時**跳過標點整理**，改走 `TextTranslator`；失敗時以原文 `deliver` 並帶 `note`。
  - 歷史項 `failureReason` 沿用既有欄位記錄翻譯提示。
- `StatusBarController.swift`：新增「輸出語言」與「翻譯引擎」兩個子選單（`NSMenuItem.state` 打勾），以及翻譯熱鍵提示行。
- `SettingsView.swift`：一般分頁新增「翻譯輸出」Section（輸出語言 Picker、翻譯引擎 Picker、翻譯熱鍵 Picker、語言包未安裝提示與「開啟系統設定」按鈕）。
- `Package.swift`：`-weak_framework Translation`，新增測試目標。

## 行為、介面與資料

- 持久化鍵：`outputLanguage`、`translationEngine`、`translationHotkeyKeyCode`。舊版升級時三者取預設值，行為與 1.3.0 相同。
- 翻譯來源文字 = 詞彙替換與猶豫詞移除之後、標點整理之前的文字。
- 翻譯輸出不再送 `TextRefiner`（`PunctuationRefinementValidator` 只接受中文詞序不變的結果，對譯文必然判否）。
- 歷史紀錄 `text`/`refinedText` 存**實際貼上**的文字；`originalText` 仍為 ASR 原文。

## 失敗與復原

| 情況 | 行為 |
| --- | --- |
| 語言包未安裝 | 貼原文；提示「尚未安裝語言包，已貼上原文」，並在偏好設定提供系統設定連結 |
| 翻譯逾時（>15s） | 取消翻譯，貼原文，提示逾時 |
| 輸出驗證未通過 | 貼原文，提示未通過 |
| macOS < 26 或框架不可用 | 翻譯選項停用；若設定殘留則貼原文並提示 |
| AFM 不可用 | 同上；建議改用 Apple 翻譯 |
| 錄音中按下另一個熱鍵 | 忽略，不改變目標語言 |

## 已決定的事項（A-050 開放問題）

- Q-050-1 → 譯文不送標點整理。
- Q-050-2 → 翻譯失敗貼原文並提示。
- Q-050-3 → 自訂詞彙替換在翻譯**之前**套用於原文。

## Invariants

- **INV-1**：起始條件為任何輸出語言設定。保證貼上的文字永不為空、永不短於原文的語意內容被整段丟棄；翻譯任一失敗路徑都貼上原文。失敗表現：翻譯失敗時貼上空字串或不貼上。
- **INV-2**：起始條件為翻譯熱鍵停用或與主熱鍵相同。保證主熱鍵行為與 1.3.0 完全一致，且不會有單一鍵碼同時觸發兩個角色。失敗表現：同一次按鍵啟動兩個任務，或主熱鍵開始輸出譯文。
- **INV-3**：起始條件為一次聽寫任務。保證目標語言在 `startRecording` 時就固定，之後的設定變更不影響進行中的任務。失敗表現：錄音中切換語言導致貼上非預期語言。
- **INV-4**：起始條件為 macOS 25 或更早、或框架缺席。保證 App 仍可啟動並完成原文聽寫。失敗表現：缺少 Translation／FoundationModels 時當機。

## Acceptance criteria

- **AC-1**：`OutputLanguage.from(rawValue:)` 對 `"source"`、`"japanese"`、`"english"` 回傳對應值，對 `""`／`"zh"`／亂碼回傳 `.source`。檢查：`TypelessCoreAITranslationTests`。
- **AC-2**：`TranslationEngineChoice` 未知值回傳 `.appleTranslation`。檢查：同上。
- **AC-3**：`TranslationResultValidator` 對空輸出、與輸入相同、含程式碼圍籬、長度比 0.1 與 10.0 的輸出皆判否；對合理譯文判是並去除包圍引號。檢查：同上。
- **AC-4**：`sanitizedTranslationKeyCode` 對不支援鍵碼、以及等於主熱鍵的鍵碼回傳 `0`；對合法且相異的鍵碼原樣回傳。檢查：`TypelessCoreAIHotkeySupportTests`。
- **AC-5**：`swift build -c release` 通過，六個既有測試目標全部通過。檢查：`swift build` + 逐一執行測試執行檔。
- **AC-6**：選單列出現「輸出語言」與「翻譯引擎」子選單，選取後打勾並持久化；偏好設定顯示相同狀態。檢查：啟動 App 以人工確認（擁有者環境）。
- **AC-7**：設定翻譯熱鍵後，按主熱鍵得到原文，按翻譯熱鍵得到所選語言；指示器顯示 `中→日` 或 `中→英`。檢查：人工確認。
- **AC-8**：移除語言包或關閉 Apple Intelligence 時，翻譯熱鍵仍貼上原文並顯示提示。檢查：人工確認。

## Validation

| 項目 | 方法 | 環境 | 狀態 |
| --- | --- | --- | --- |
| AC-1…AC-4 | 新增與既有執行檔測試（先紅後綠） | 本機 `swift build` | 待執行 |
| AC-5 | `swift build -c release` 與六個測試執行檔 | 本機 | 待執行 |
| AC-6…AC-8 | 建置 app bundle 後人工操作 | 擁有者 Mac（macOS 27） | 需擁有者確認；主持端僅能驗到建置與啟動 |

限制：主持端無法代替擁有者按實體修飾鍵，也無法確認語言包安裝狀態。AC-6 至 AC-8 在擁有者回報前維持未證實。

## Minimality check

- **Adequacy**：B（選單列切換 + 指示器）與 C（第二熱鍵）兩項皆有對應元件；引擎選擇以單一 enum 加兩條實作路徑滿足。無遺漏的已接受成果。
- **Scope**：未加入語言包下載 UI、未加入日英 ASR、未加入 F 方案面板。每個新檔都對應一條驗收標準。
- **Subtraction**：曾考慮不新增 `TextTranslator`，直接在 `HotkeyManager` 內呼叫兩個框架；因為需要逾時、session 快取與輸出驗證，內嵌會讓已達 675 行的 `HotkeyManager` 更難測試，故保留獨立 actor。曾考慮不做輸出驗證；AFM 路徑會輸出前言與程式碼圍籬，無驗證會直接貼進使用者文件，故保留。曾考慮把語言標記做成新的 overlay 元件；改為沿用既有 `show(text:)` 字串前綴，不新增 UI 元件。
- **Trace**：一次翻譯聽寫＝錄音 → ASR → 替換 → 一次翻譯呼叫 → 貼上。相對原本流程只多一次呼叫，且取代（而非疊加）標點整理呼叫，因此延遲增加有限。Session 依 target 快取，避免每次重建。
- **Proof**：純邏輯以自動測試證明；端到端需要擁有者人工確認，已在 Validation 標明。
