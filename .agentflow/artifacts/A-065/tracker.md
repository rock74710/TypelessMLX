# A-065 追蹤

目標：實作 tinykoe 建議⑥「本機使用統計」。只存每日次數、字數與被門檻擋下的短按次數。

狀態：4/4 完成。設計見 [design.md](design.md)。

## Tasks

- [DONE] T-1 — 純邏輯 `UsageStatistics`

  路徑：`TypelessMLX/WorkflowSupport/UsageStatistics.swift`、`TypelessMLX/Tests/Workflow/main.swift`。

  驗收：AC-1 至 AC-4、AC-6、INV-1、INV-4。

- [DONE] T-2 — 儲存 `UsageStore`

  路徑：`TypelessMLX/Sources/UsageStore.swift`、`TypelessMLX/Sources/AppState.swift`。

  驗收：AC-5、INV-2。寫入位置 `~/.local/share/typelessmlx/usage.json`，權限 0600。

- [DONE] T-3 — 接上聽寫與短按

  路徑：`TypelessMLX/Sources/HotkeyManager.swift`。

  驗收：INV-3。成功交付才記次數；短按另計；失敗、取消、歷史重試、語音指令不計。

- [DONE] T-4 — 偏好設定的熱力圖與清除

  路徑：`TypelessMLX/Sources/SettingsView.swift`。

  驗收：最近 12 週熱力圖、本月合計、開關、清除按鈕。實機顯示待 V-1 至 V-3。

## Recovery

更新時間：2026-12-20。

目前項目：四項皆完成，`./scripts/test-upgrade.sh` 七個測試執行檔通過，已提交。

最後已證明結果：新測試在實作補上前無法編譯（紅燈已確認），補上後通過；獨立審查找出的缺陷已修正。

阻擋：無。V-1 至 V-3 需擁有者實機驗證。

下一步安全動作：擁有者實機跑 V-1 至 V-3，以及 A-064 的 V-1 至 V-3、A-053 的 V-5 與 V-6；Q-064-1 與 Q-064-2 依擁有者指示擱置。
