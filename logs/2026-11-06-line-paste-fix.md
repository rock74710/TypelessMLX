# 2026-11-06 修正 LINE 無法輸入

## 做了什麼

從日誌確認 LINE 當下 `TextPaster` 回報 `Delivery: retained`，辨識本身正常。
原因是 `captureTarget()` 的 Accessibility 條件太嚴，判定「目標已變更」而把文字留在歷史。
改成盡量抓取目標資訊、只比對抓到的項目，並移除與貼上無關的 AX 可寫性檢查。

## 變更的檔案

- `TypelessMLX/Sources/TextPaster.swift`：`PasteTarget` 的 window/field/selection 改為選擇性；
  移除 role 白名單與 `AXUIElementIsAttributeSettable` 檢查；`eligibility(for:)` 改為部分比對。
- `TypelessMLX/WorkflowSupport/PasteTransaction.swift`：新增純函式 `capturedFactsAgree(_:)`。
- `TypelessMLX/Tests/Workflow/main.swift`：新增 4 個比對規則案例。
- 提交 `e1ee390`。

## 問題與決策

擁有者實測 `/tmp/axprobe/probe` 顯示，連一般的 `AXTextArea` 都回報
`valueSettable=false selSettable=false`。由於貼上走 CGEvent Cmd+V，不需要 AX 寫入權限，
該檢查屬於誤擋，因此直接移除而非放寬。安全輸入欄位的阻擋全部保留。
獨立審查（full 深度）給出 Outcome/Minimality/Conformance 全 PASS。

## 未完成項目

- 尚未在 LINE 實機驗證，需要擁有者按快捷鍵確認。
- 審查提出的非阻擋風險：LINE 這類只抓到 pid 的情況，若錄音期間在同一 App 內換視窗，
  可能貼到另一個視窗；另外焦點在非文字元件時仍會送出 Cmd+V。兩者都留作提案，未實作。
