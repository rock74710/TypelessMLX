# A-064 追蹤

目標：依 `docs/explain/2026-12-20-tinykoe-lessons.html` 的建議順序，完成第一步與第二步（誤觸防護、中英文空格），並更正該文件對剪貼簿還原的錯誤描述。

狀態：3/5 完成。設計見 [design.md](design.md)。

## Tasks

- [DONE] T-0 — 核對六項建議與現況

  來源：A-064「上一次的建議都可以使用」。

  結果：①剪貼簿還原已實作於 `TypelessMLX/WorkflowSupport/PasteTransaction.swift`，建議文件描述有誤；②④ 本輪實作；③⑤⑥ 需擁有者決定，列為 Questions。

- [DONE] T-1 — hold 模式最短按壓門檻

  路徑：`TypelessMLX/HotkeySupport/HoldHotkeyState.swift`、`TypelessMLX/Sources/HotkeyManager.swift`、`TypelessMLX/Sources/AppState.swift`、`TypelessMLX/Sources/SettingsView.swift`。

  驗收：AC-1、INV-1。離線以狀態機測試證明；指示器與麥克風的實際行為待 V-1。

- [DONE] T-2 — 雙擊模式

  路徑：`TypelessMLX/HotkeySupport/DoubleTapDetector.swift`、`HotkeyManager.swift`、`SettingsView.swift`。

  驗收：AC-2。實機啟停待 V-2。

- [DONE] T-3 — 中英文之間自動加空格

  路徑：`TypelessMLX/TextSupport/CJKSpacing.swift`、`HotkeyManager.swift`、`AppState.swift`、`SettingsView.swift`。

  驗收：AC-3、AC-4、AC-5、AC-6、INV-2、INV-3。實際貼上待 V-3。

- [BLOCKED] T-4 — ③ Sparkle＋CI、⑤ 引擎抽套件、⑥ 使用統計

  阻擋原因：③ 需要 Apple Developer 帳號與公證決定；⑤ 是跨 26 個檔案的重構，風險最高；⑥ 需決定要不要在本機留下使用紀錄。皆待擁有者回答 devlog 的 Questions。

## Recovery

更新時間：2026-12-20。

目前項目：T-1、T-2、T-3 已實作並通過 `./scripts/test-upgrade.sh`（七個測試執行檔）；T-4 待擁有者決定。

最後已證明結果：七個離線測試執行檔全部通過，新增的門檻、雙擊、空格測試在修正前先行失敗、修正後通過。

阻擋：T-4 待擁有者回答；V-1／V-2／V-3 需實機。

執行中的處理程序：無。

下一步安全動作：擁有者實機跑 V-1／V-2／V-3；回答 T-4 的三項選擇後再排後續。
