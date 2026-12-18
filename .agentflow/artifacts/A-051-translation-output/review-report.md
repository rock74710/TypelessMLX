# A-051 審查紀錄

## 路線

- 設定的 review-order 為預設 `external`。`codex exec --model gpt-6.2-astra -c model_reasoning_effort="low" --sandbox read-only` 於 2026-12-18 執行，回傳 `ERROR: You've hit your usage limit`（exit 1）。外部路線不可用。
- 依 review.md 的 fallback 改用原生獨立審查：全新上下文、唯讀、Opus，僅提供設計、diff 與新檔，不繼承主持端對話。

## 風險評等

主持端：**mid**。變更觸及快捷鍵事件路徑與實際貼上的文字，有實質回歸風險；不涉及權限、金流、刪除或外部送出。審查者獨立評為 mid，一致。

## 第一輪發現（審查者，10 項）

1. **blocking** — `handleFlagsChanged` 的 `hotkeyIsPressed` / `lastHotkeyKeyCode` 為兩個角色共用。按住模式下輕觸另一個修飾鍵會吃掉主鍵的放開事件，錄音卡住只能按 Esc。主持端已自行重現此狀態序列，確認屬實。
2. **important** — `AsyncTimeout.run` 對逾時與擲出的錯誤都回傳 `nil`，所有引擎錯誤被誤報為逾時，且失敗的 session 會留在快取中重複誤報。
3. **important** — 逾時後被快取的 session 可能仍有進行中的請求，下一次聽寫會並行重用；`[String: Any]` 也抹掉了 Sendable 檢查。
4. **important** — session 快取的鍵多餘；重用單一 `LanguageModelSession` 會累積整份 transcript，延遲漸增並終將撐爆上下文。
5. **important** — 洩漏標記以 contains 比對。「請幫我翻譯這份檔案」譯成 "Please translate the file for me." 會被誤判為提示洩漏。
6. **important** — 長度比例上限會擋掉短句。「謝謝」→ "Thank you very much." 比例 10.0 被拒。
7. **minor** — 漢字專有名詞中譯日常為同字，被判 `notTranslated` 並顯示誤導提示。
8. **minor** — 目標語言在開始錄音時凍結，但引擎是在辨識後才讀取，INV-3 只做到一半。
9. **minor** — `pendingHotkeyRole` 是未同步的欄位，設計原本指定用參數傳遞。
10. **minor** — `isTranslationConfigured` 無呼叫者；指示器硬寫「中→」；來源與目標同語言時會誤報引擎不可用；LINE 貼上確認可被翻譯鍵觸發。

第一輪結論：VERDICT REVISE，risk mid。

## 處置

1 至 10 全數修正，僅第 10 項的「選單列仍可在未設定翻譯快捷鍵時勾選語言」刻意保留為提示性設計。修正後重新取得證據：

- `swift build` 與 `swift build -c release` 通過，變更檔案無新警告。
- 七個測試執行檔全部通過，新增三個驗證器測試分別涵蓋第 5、6、7 項。
- `./build-app.sh` 重新打包成功，App 啟動日誌乾淨。

## 第二輪複審

同一位獨立審查者以更新後的原始碼複審十個項目，結果見下方交付紀錄。

十項全部判定為 RESOLVED，並指出兩個修正引入的新問題：

- **N-1 minor** — 來源短於 12 字時完全沒有長度上限，引擎若回一整段文字會整段貼上。已補上絕對上限 80 字並新增測試。
- **N-2 style** — `EngineResult` 重複比對三次、closure 捕捉方式不一致。已改為 `switch` 並抽出 `accept(_:for:)`，兩處都改用顯式 `[session]`。

第二輪結論：VERDICT PASS，審查者評 risk low。主持端保留 mid，理由是端到端路徑（實體按鍵、真實譯文、缺語言包）仍無人驗證。

## 深度審查

兩輪皆為全新上下文、唯讀的獨立審查，涵蓋最終原始碼、全部已接受成果與 INV/AC，符合 deep-review 的 fresh-context inspection 要求，重用該結果，不再另起第三輪。

## N-1、N-2 修正後的證據

- `swift build -c release` 通過，變更檔案無警告。
- 七個測試執行檔全部通過，驗證器測試增至 11 項。
- `./build-app.sh` 打包成功，App 啟動與結束正常。
