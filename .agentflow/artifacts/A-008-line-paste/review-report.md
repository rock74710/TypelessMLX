# 審查報告：放寬貼上目標判定（A-008）

Reviewed commit: e1ee390f2fae69883bf9b2bb81551154e9b0e64d
* _2026-11-06 10:49:35 +0800 (claude-opus-5/low)_

Outcome: PASS
Minimality: PASS
Conformance: PASS

Verdict: PASS

## Self-check

Self-check: 我檢視了 e1ee390 的完整 diff、TextPaster.swift 全檔、PasteTransaction.swift 的 capturedFactsAgree 與 blockedResult、Tests/Workflow/main.swift:142-145 的四個新案例，並 grep 全庫確認唯一生產呼叫點是 HotkeyManager.swift:178；未重跑建置與測試（重用協調者證據），未在 LINE 實機驗證，未修改任何原始碼、測試或設定檔。

實際檢查的內容：

- `git show e1ee390f2fae69883bf9b2bb81551154e9b0e64d` 全量 diff（3 檔、47+/27-）。
- `/Users/schsu/Documents/Projects/speech/typelessmlx/TypelessMLX/Sources/TextPaster.swift` 全檔（1-108），確認 `focusedField`、`secureInputActive`、`postPasteEvent` 與新判定的互動。
- `/Users/schsu/Documents/Projects/speech/typelessmlx/TypelessMLX/WorkflowSupport/PasteTransaction.swift` 1-60，確認 `capturedFactsAgree` 與 `blockedResult` 的對應。
- `/Users/schsu/Documents/Projects/speech/typelessmlx/TypelessMLX/Tests/Workflow/main.swift:142-145` 四個新案例。
- 以 grep 全庫搜尋 `PasteTarget`、`captureTarget`、`eligibility(for`、`capturedFactsAgree` 的所有呼叫點，唯一生產呼叫點是
  `/Users/schsu/Documents/Projects/speech/typelessmlx/TypelessMLX/Sources/HotkeyManager.swift:178`。

未執行的部分：

- 未重跑 `swift build -c release`、`swift run -c release TypelessMLXWorkflowTests`、`./build-app.sh --install`；依委託重用協調者證據（brief 第 28-33 行）。
- 未在 LINE 實機驗證貼上（需擁有者操作，與 brief 記載一致）。
- 未修改任何原始碼、測試或設定檔；唯一寫入是本報告。

## 審查重點回應

1. 移除 `AXUIElementIsAttributeSettable` 檢查是否正確 — 正確。貼上路徑是
   `TextPaster.postPasteEvent()`（TextPaster.swift:99-107），透過 `CGEvent` 在 HID tap 發送 Cmd+V 按鍵。
   App 自行處理該按鍵，與 AX `kAXValueAttribute` / `kAXSelectedTextAttribute` 是否可寫無關。
   原本的 `guard valueSettable || selectedTextSettable`（舊 TextPaster.swift）是與交付機制不相干的門檻，
   正是擁有者 probe 輸出 `valueSettable=false selSettable=false` 卻仍可手動貼上的原因。移除屬於修正而非放寬。

2. 安全輸入欄位是否仍被阻擋 — 是，且有三道：`captureTarget` TextPaster.swift:52、
   `eligibility` TextPaster.swift:74、`postPasteEvent` TextPaster.swift:100 都檢查 `secureInputActive`。
   `secureInputActive`（TextPaster.swift:44-48）本身未被本次變更觸及。
   移除 role 白名單不影響密碼框：密碼框的 role 本來就是 `kAXTextFieldRole`，原本也在白名單內，
   實際擋下它的一直是 `kAXSecureTextFieldSubrole` 判定。無回歸。

3. pid 比對是否足夠 — 足以防止貼到「不同 App」，但不足以區分同一 App 的不同視窗。
   見下方 Finding 1；屬已知限制而非本次新增的缺陷。

## Findings

- Finding 1（非阻擋，已知限制）：`TextPaster.swift:76-84`。當 `focusedField()` 回傳 nil（LINE 等不提供
  AX 焦點資訊的情形），`window`、`field`、`selection` 三項皆為 nil，`capturedFactsAgree` 回傳 true，
  判定只剩 pid 相同。使用者若在錄音期間切換到同一 App 的另一個視窗（例如另一個 LINE 聊天室），
  文字會貼進錯誤的聊天室。此為放寬的必然代價：該情形下 AX 本來就沒有可用的視窗識別，無更強的可比資訊。
  擁有者在 A-007 接受的預設比此更寬（「只要有權限且非安全欄位就貼上」），故在範圍內。建議未來以
  `NSWorkspace` 的視窗編號或 CGWindowList 補強，列為提案而非本次修補。

- Finding 2（非阻擋，觀察）：`TextPaster.swift:51-71`。移除 role 白名單後，焦點在非文字元件
  （按鈕、清單、Finder 檔案列表）時 `captureTarget` 仍回傳目標，Cmd+V 會送到該情境，可能觸發
  App 層的非文字貼上行為（例如 Finder 貼上檔案）。這是擁有者接受的方向，且 role 白名單在 LINE
  場景下本就取不到值，無法同時保留。不構成阻擋。

- Finding 3（非阻擋，設計品味）：`PasteTransaction.swift:7`。`[Bool?]` 的編碼遺失了「哪一項不符」
  的資訊，`eligibility` 只能回傳籠統的 `.targetChanged`，不利於 LINE 類問題的日後診斷記錄。
  若未來需要日誌定位，建議改回傳不符項的名稱。不影響本次行為正確性。

- 無阻擋性缺陷。`capturedFactsAgree` 的語意（nil 視為同意、false 阻擋）與 TextPaster.swift:77-83
  建構 comparisons 的方式一致：`target.X.map { now.X.map { 相等 } ?? false }` 正確地把
  「當時抓到、現在消失」對應成 false 而非 nil。四個測試案例涵蓋全 nil、部分相符、相符項改變、
  已抓取項消失四種分支，覆蓋足夠。

## Minimality

獨立嘗試的簡化方案（僅分析，未編輯檔案）：

1. 刪除 `capturedFactsAgree`，把 `TextPaster.swift:77-84` 內聯成單一布林式：
   `(target.window.map { ... } ?? true) && (target.field.map { ... } ?? true) && (target.selection.map { ... } ?? true)`。
   這可同時刪掉 `PasteTransaction.swift:5-9` 的公開函式與 `Tests/Workflow/main.swift:142-145` 的四行測試，
   淨減約 10 行，且行為完全相同。確認此方案在功能上成立。
   判定不阻擋的理由：`TextPaster` 依賴 AX 與 `NSWorkspace`，在測試目標中無法驅動；
   把判定規則抽到 `TypelessMLXWorkflowSupport`（測試唯一可 import 的模組）是本次放寬邏輯
   取得自動化覆蓋的唯一途徑。該抽象是 2 行純函式，無狀態、無新依賴，是可測性接縫的最小形式，
   不是推測性的通用化。

2. 合併 `captureTarget` 與 `eligibility` 的重複抓取：`eligibility` 內部再呼叫一次 `captureTarget`，
   造成第二次 AX 往返。合併不可行且不應做：兩次抓取的時間差正是比對「目標是否改變」的根據，
   不是冗餘。

3. 重用既有的 `PasteEligibility` 直接表達放寬（讓 `captureTarget` 在資訊不足時回傳 nil、
   由 `eligibility` 的 `guard let target` 分支放行）：不可行。`target == nil` 目前對應
   `.targetChanged`（阻擋），改變其語意會讓「從未抓到目標」與「目標已改變」無法區分，
   並讓 HotkeyManager.swift:178 的 nil 回傳同時代表放行與拒絕。較小的設計在此反而不正確。

結論：未發現仍能滿足 Ask 的更小設計。Minimality: PASS。

## Conformance

- 變更檔案與 brief 第 51 行宣告的 `changed_files` 完全一致，無額外檔案、無重命名、無重排版、無新依賴。
- 無與本次結果無關的相鄰行為修補。
- 實作比擁有者 A-007 接受的預設保守（仍比對抓到的視窗、欄位、選取範圍），落在已接受範圍內，
  未新增未經授權的行為。
- 新增的概念只有一個（`capturedFactsAgree`），其歸屬是 A-008 的擁有者結果：
  讓 AX 資訊不完整的 App 可貼上，並為該判定提供可測接縫。
- 提交訊息為 Conventional Commits（`fix(paste): ...`），單一邏輯單元。
- 符合性判定見檔首的 verdict 區塊。
