# A-051 追蹤 — 翻譯輸出與語言切換

目標：依 A-050 的 B+C 方案加入日文／英文翻譯輸出，並讓使用者選擇 Apple 翻譯或 AFM。

整體狀態：DONE — 8/8 完成。AC-6…AC-8 待擁有者人工確認。

設計：[design.md](design.md)

## Tasks

- [DONE] T-1 — 純邏輯型別與驗證器

  來源：A-051。

  成果：`OutputLanguage`、`TranslationEngineChoice`、`TranslationResultValidator` 可用且有測試。

  路徑：`TypelessMLX/TextSupport/OutputLanguage.swift`、`TranslationEngineChoice.swift`、`TranslationResultValidator.swift`、`TypelessMLX/Tests/Translation/main.swift`、`Package.swift`。

  驗收：AC-1、AC-2、AC-3。

  下一步：先寫失敗測試再實作。

- [DONE] T-2 — 翻譯熱鍵鍵碼淨化

  來源：A-051（C 方案）。

  成果：`sanitizedTranslationKeyCode` 排除不支援與撞鍵。

  路徑：`TypelessMLX/HotkeySupport/HotkeyDefinition.swift`、`TypelessMLX/Tests/HotkeySupport/main.swift`。

  驗收：AC-4、INV-2。

- [DONE] T-3 — AppState 設定

  成果：三個新 `@AppStorage` 與計算屬性，升級後預設維持 1.3.0 行為。

  路徑：`TypelessMLX/Sources/AppState.swift`。

  驗收：INV-2、AC-6。

- [DONE] T-4 — TextTranslator（兩條引擎路徑）

  成果：Apple `TranslationSession(installedSource:target:)` 與 AFM 兩路徑，含逾時、session 快取、失敗分類。

  路徑：`TypelessMLX/Sources/TextTranslator.swift`、`Package.swift`（weak_framework Translation）。

  依賴：T-1。

  驗收：INV-1、INV-4、AC-8。

- [DONE] T-5 — HotkeyManager 雙熱鍵與翻譯步驟

  成果：角色解析、任務期間固定目標語言、翻譯取代標點整理、失敗回退原文。

  路徑：`TypelessMLX/Sources/HotkeyManager.swift`。

  依賴：T-2、T-3、T-4。

  驗收：INV-1、INV-2、INV-3、AC-7。

- [DONE] T-6 — 選單列子選單與指示器標記

  成果：「輸出語言」「翻譯引擎」子選單打勾、熱鍵提示行、指示器顯示 `中→日`。

  路徑：`TypelessMLX/Sources/StatusBarController.swift`、`RecordingOverlay.swift`。

  依賴：T-3。

  驗收：AC-6、AC-7。

- [DONE] T-7 — 偏好設定「翻譯輸出」Section

  成果：輸出語言、翻譯引擎、翻譯熱鍵三個控制項與語言包提示。

  路徑：`TypelessMLX/Sources/SettingsView.swift`。

  依賴：T-3。

  驗收：AC-6。

- [DONE] T-8 — 建置、測試與文件

  成果：`swift build -c release` 與七個測試目標通過；更新 README／說明文件與 devlog 回覆。

  依賴：T-1…T-7。

  驗收：AC-5。

## Recovery

更新時間：2026-12-18 16:35 +0800。

目前項目：無，全部任務完成。

最後已證結果：八項任務完成。`swift build -c release` 通過；七個測試執行檔通過（AC-1…AC-5）；`otool -L` 確認 Translation 與 FoundationModels 為 weak 連結；`./build-app.sh` 打包成功，App 啟動與結束正常。兩輪獨立審查（唯讀、全新上下文）的十二項發現全部處理完畢，第二輪 VERDICT PASS。審查紀錄見 [review-report.md](review-report.md)。

阻塞：無。AC-6…AC-8（選單列勾選、雙熱鍵實際按鍵、缺語言包行為）需擁有者在自己的機器上確認，主持端無法代按實體修飾鍵。

執行中的處理程序：無。

下一個安全動作：等待擁有者人工確認 AC-6…AC-8；若要發布需另行授權。
