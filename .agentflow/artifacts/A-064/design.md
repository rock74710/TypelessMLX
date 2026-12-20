# A-064 借鏡 tinykoe：誤觸防護與中英文空格

## 概觀

擁有者接受 `docs/explain/2026-12-20-tinykoe-lessons.html` 的六項建議。本輪依該文件的「建議順序」執行第一步與第二步，並先更正該文件的一項事實錯誤。

- 事實更正：建議①「剪貼簿還原」**本專案已經做到**。`TypelessMLX/WorkflowSupport/PasteTransaction.swift` 在 `clearContents()` 之前已快照全部 pasteboard items，貼上事件送出兩秒後寫回（`stagePasteboard`／`restore`／`writeSnapshot`），並以 owner type 驗證期間沒有別人改過剪貼簿。該文件描述的缺失不存在，本輪不改此處。
- 本輪實作：② 最短按壓門檻與雙擊模式、④ 中英文之間自動加空格。
- 本輪不實作，待擁有者決定：③ Sparkle 自動更新與 CI 簽章發版（需要 Apple Developer 帳號與公證流程）、⑤ 把引擎抽成獨立套件（跨 26 個檔案的重構）、⑥ 本機使用統計。這三項見 devlog 的 Questions。

授權來源：A-064「godev 上一次的建議都可以使用，開工」。

## 方法

### ② 最短按壓門檻（hold 模式）

現況：hold 模式按下即 `startPreparation()` → 開麥克風、顯示浮動指示器；放開後若 `taskDuration < 0.3` 才取消。輕碰 Right Option 會閃一次指示器並短暫開啟麥克風。

改法：把「是否真的要錄」的判斷移到開始之前。`HoldHotkeyState` 新增一個預備階段 `armed`：按下時進入 `armed` 並由 `HotkeyManager` 排程 `minimumPressSeconds`（預設 0.2 秒）後才呼叫 `startRecording`。在門檻之前放開，狀態回到 `idle`，不開麥克風、不顯示指示器、不寫歷史。

toggle 模式不套用門檻：在 toggle 模式「按一下」就是使用者要的手勢，加門檻會讓它變得遲鈍。

### ② 雙擊模式

`hotkeyMode` 新增第三個值 `doubleTap`。純邏輯放在 `TypelessMLX/HotkeySupport/DoubleTapDetector.swift`：記錄前一次按下的時間，兩次按下相距在 `window`（0.35 秒）之內才回報 `.toggle`；否則只記錄時間不動作。錄音中再雙擊一次停止。

### ④ 中英文之間自動加空格

新增 `TypelessMLX/TextSupport/CJKSpacing.swift`，函式 `insertingCJKLatinSpaces(_:)`：在 CJK 字元（漢字、假名、諺文）與 ASCII 英數字的交界插入一個半形空格。兩側已有空白、交界另一側是標點或符號時不插入。函式為冪等。

套用位置：`HotkeyManager.deliver(...)` 新增 `applySpacing` 參數，只有一般聽寫路徑傳 `true`。片語展開（必須逐字還原使用者存的文字）、翻譯輸出、語音指令改寫一律不套用。

設定 `insertCJKLatinSpace` 預設 **off**，升級後行為與 1.5.0 相同。

## 介面

- `AppState`：`@AppStorage("hotkeyMinimumPressSeconds") var hotkeyMinimumPressSeconds: Double = 0.2`、`@AppStorage("insertCJKLatinSpace") var insertCJKLatinSpace: Bool = false`。`hotkeyMode` 合法值增加 `doubleTap`。
- `HotkeySupport`：`HoldHotkeyState` 新增 `arm()`／`armedPressCompleted()`／`cancelArming()`；新增 `public struct DoubleTapDetector`。
- `TextSupport`：`public func insertingCJKLatinSpaces(_ text: String) -> String`。
- `SettingsView`：模式 Picker 增加雙擊選項；「按住模式」下顯示最短按壓時間；文字處理區塊增加中英文空格開關。

## Invariants

- INV-1：門檻未達成的按壓不得產生任何可觀察副作用——不開麥克風、不顯示指示器、不新增歷史。
- INV-2：中英文空格只改動空白字元；移除所有插入的空格後，文字與輸入完全相同。
- INV-3：片語展開的輸出逐字等於使用者儲存的內容，不受空格設定影響（延續 A-053）。
- INV-4：預設設定下（門檻 0.2 秒、空格關閉、模式仍為 toggle），行為與 1.5.0 相同。
- 未新增系統不變式登錄檔：本輪的保證都屬於本設計的局部保證，`.agentflow/sys-invariants.md` 不存在且本輪沒有需要跨輪固定的新保證。

## Acceptance criteria

- AC-1：hold 模式下按壓 0.1 秒 → 不進入錄音；按壓 0.5 秒 → 進入錄音。（`HoldHotkeyState` 單元測試＋V-1 實機）
- AC-2：雙擊模式下兩次按下相距 0.2 秒 → 開始錄音；相距 1.0 秒 → 不動作。（`DoubleTapDetector` 單元測試）
- AC-3：`insertingCJKLatinSpaces("我用Swift寫了3個檔案放在GitHub上")` == `"我用 Swift 寫了 3 個檔案放在 GitHub 上"`。
- AC-4：對已含空格的文字再套用一次，結果不變（冪等）。
- AC-5：開關關閉時，交付文字與 1.5.0 完全相同。
- AC-6：片語展開、翻譯、語音指令的輸出不套用空格。

## Validation

- 離線：`./scripts/test-upgrade.sh`（七個測試執行檔）。新測試加入既有的 `TypelessCoreAIHotkeySupportTests` 與 `TypelessCoreAIGainAndTextTests`，不新增 target，腳本不需改。
- 新測試先失敗再通過：門檻與雙擊的狀態機、空格函式的邊界（英文與標點相鄰、既有空格、全形標點、數字、冪等）。
- 無法離線證明，需擁有者實機驗證：
  - V-1：hold 模式輕碰 Right Option 不再閃指示器。
  - V-2：雙擊模式實際啟動與停止錄音。
  - V-3：開啟空格後，實際貼入的中英混排文字有空格。

## Minimality check

- 需求是否都有對應？是：②→T-1／T-2，④→T-3，①→事實更正，③⑤⑥→Questions。
- 有沒有更簡單的做法？門檻可以只沿用現有的 `taskDuration < 0.3` 事後取消，但那不會消除指示器閃動與麥克風開啟，正是建議要解決的問題，所以保留排程式門檻。空格可以直接寫在 `HotkeyManager` 裡，但放進 `TextSupport` 才能離線測試，且與既有文字處理（`TextCleanup`、`SnippetService`）一致。
- 有沒有超出授權的東西？③⑤⑥ 不在本輪實作，只列為問題。
