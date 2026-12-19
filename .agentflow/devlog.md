# STATUS

專案: TypelessCoreAI

筆記本: .agentflow/devlog.md — root.

工作目錄: /Users/schsu/Documents/Projects/speech/typelesscoreai

分支: feat/apple-speech-transcriber

目前工作: A-053 片語展開、情境感知、語音指令模式已實作並通過離線檢查，見 [tracker.md](artifacts/A-053-three-features/tracker.md)。

已驗證: 本機 `swift build -c release`、七個離線測試執行檔與 `./build-app.sh` 全部通過（2026-12-19）。

下一步: 擁有者實機執行 design.md 的 V-5 與 V-6，並回答 Q-053-1、Q-053-2、Q-052-1。A-026 的 origin、建置腳本及 LINE 驗證仍待處理。

封存紀錄: .agentflow/devlog.archive.md（A-001 至 A-051）。

---

# → 詢問 / A-052 (schsu)

+ 1. 要 2.要 ，準備好就可以發佈了

答覆 Q-051-1：選了翻譯語言但未設定快捷鍵時，自動指派一個預設鍵。
答覆 Q-051-2：納入 1.4.0 發布。並授權發布。

# → 回覆 / A-052

[GitHub 最新版](https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.4.0)。公開 main 與 v1.4.0 標籤同為 d53b3e2。已核對上傳 DMG 的 SHA-256 與本機一致（e4147da9…）。Developer ID 簽章通過 `codesign --verify --deep --strict`，七組測試通過，公開樹另行 `swift build -c release` 驗證無漏檔。未公證。

Q-051-1 已實作：在選單列或偏好設定選擇日文／英文而尚未設定翻譯快捷鍵時，App 自動指派偏好順序中第一個未被佔用的修飾鍵（預設 Right Command）並通知。新增四項鍵碼測試。

本機分支已推上 origin（舊 TypelessMLX 遠端）；公開 repo 沿用既有做法累加一個 squash commit，未 force push。

未驗證：實體按鍵、真實譯文、缺語言包行為。

## 開放問題

- Q-052-1: 是否要為 1.4.0 申請 Apple 公證？

---

# → 詢問 / A-053 (schsu)

+ godev 開工前面的提案

# → 回覆 / A-053

* _2026-12-19 12:05:14 +0800_

1. 「godev 開工前面的提案」

   三個功能都已實作並通過本機離線檢查：片語展開、情境感知、語音指令模式。說出觸發詞可貼上預存的整段文字；開啟情境感知後，macOS 原生辨識會收到游標前文字抽出的候選詞；設定指令快捷鍵後，選取文字再說「改短一點」可改寫選取內容。預設設定不改變 1.4.0 的行為：沒有片語、情境感知關閉、指令快捷鍵停用。

   設計與追蹤: [design.md](artifacts/A-053-three-features/design.md)、[tracker.md](artifacts/A-053-three-features/tracker.md)

   **Key Records — read these first**

   - [design.md](artifacts/A-053-three-features/design.md)

     三個功能的契約：不變式、驗收條件、驗證方式與最小性檢查。要判斷某個行為是否符合預期，先看這一份。

   - [review-report.md](artifacts/A-053-three-features/review-report.md)

     獨立審查的完整發現與風險評估。想知道哪些地方曾經有問題、怎麼修的，看這一份。

   - [tracker.md](artifacts/A-053-three-features/tracker.md)

     每個階段的成果、路徑、已證明與未證明的項目，以及剩下的一項工作。

   已驗證（本機）：`swift build -c release` 通過；七個離線測試執行檔全部通過；`./build-app.sh` 產生 App 與 DMG。獨立審查提出的四項主要缺陷與八項次要項目全部修正後重跑全部測試。

   未驗證：實體按鍵、真實的 Apple Intelligence 改寫、從其他 App 實際讀取欄位文字、實際貼上。這些需要你在實機上執行 design.md 的 V-5 與 V-6。

   兩項與提案不同的地方：設計指定的中文斷詞工具在本機實測不可用（`NLTokenizer` 會略過整段中文，`NLTagger` 對中文姓名回傳空值），已改用 `CFStringTokenizer`；語音指令在 App 不提供 `AXSelectedText` 時目前直接拒絕執行，提案的 Cmd+C 備援尚未實作，見 Q-053-2。

## Questions (batched — each with a suggested default)

- Q-053-1: 是否要另案要求所有原生辨識路徑一律在本機執行？目前只有情境感知的欄位詞受此限制；既有的即時預覽與舊版檔案辨識維持原狀。

  建議預設：先不要。全面強制會讓沒有安裝本機語言資產的使用者失去現在可用的辨識功能，即使從未開啟情境感知。

  - ans:依建議

- Q-053-2: 語音指令是否要實作提案的 Cmd+C 備援？在不提供 `AXSelectedText` 的 App 裡，目前會顯示原因並拒絕執行，不會動到文件。

  建議預設：先不要。備援必須先保存再還原剪貼簿，遇到其他程式同時寫入剪貼簿時風險較高；先用實機確認有多少常用 App 真的需要它。

  - ans:依建議

- Q-052-1: 是否要為 1.4.0 申請 Apple 公證？（沿用上一輪，尚未回答）

  建議預設：要。公證可以免除使用者第一次開啟時的右鍵開啟步驟。

  - ans:依建議

---

# → 詢問 / A-054 (schsu)

