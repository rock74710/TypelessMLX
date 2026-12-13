# Arion 比較調查

## 追加：低音量與氣音查核

同日使用 rg 搜尋 quiet dictation、input gain、氣音、气音、whispering 等詞。讀取 capture.go、gain.go、microphone.go、bootstrap/app.go、bootstrap/actions.go 與 preferences_test.go。

已驗證：設定為 -6 至 +12 dB，每格3 dB，預設0。capture.go:183 逐樣本乘上增益並限制範圍；:185 交給辨識。啟動及偏好變更均呼叫 SetGain。這是完整接線的軟體增益功能。

未找到專用氣音模型、模式或準確率評測。README 宣稱 quiet dictation／低聲口述。尚未取得使用者所指的氣音宣傳原文。增益會放大雜音是技術推論；不據此保證氣音效果。未執行實機測試。

完整分析：../docs/explain/2026-11-05-arion-comparison.html

## 時間軸

| 時間 | 動作 | 結果 |
|---|---|---|
| 2026-11-05 | GitHub 查閱與淺層下載 | Arion 3b1acc15ce251014ba720ee333c3cd74a75ea49b |
| 同次調查 | 獨立本地研究 | HEAD 6c64a5f3df39703f1bf81a999b2c1a5b6fe4dec4 加既有工作目錄變更 |
| 同次調查 | 程式對照與 QC | 9.2/10，通過 |

目前未等待他人。實機品質與延遲仍待後續驗收。

## 對方說了什麼

Arion 提供本機語音辨識、結束後整理、修正學習與受控輸入。

## 對方提供了什麼

公開 Git 原始碼、ADR、原生測試、CI 與發布限制文件。非使用者附件；未計算整個儲存庫大小。

## 我分析看到什麼

最重要：本地 TextPaster.swift:38 沒有剪貼簿 changeCount 保護。第 90–92 行送出事件後就回傳成功。

Arion paste.m:100–165 核對所有權及目標。paste.go 序列化交易。送出後 Outcome=Unknown，不證明目標接收。

本地已有 preview、字典、歷史、四項測試與17個真實音檔評測。預設為 macos-speech。不可重複建議這些已有能力。

Arion production ValidateRewriteDelivery 僅檢查傳輸與控制標記。歷史 fidelity validator 非生產保證。

## 我們能做什麼

先補貼上保護與隔離測試，再補模型完整性。分階段導入錯詞對照。新 ASR 先比較，不改預設。

實作前最該確認：目標改變時，結果應保留歷史，還是顯示手動複製？此偏好不阻擋剪貼簿版本保護。

暫不重寫 Go/MyGo、Windows IME、拼音或同步。完整六組分析與驗收條件見 HTML。

## 索取清單

調查不需補件。後續實作需確認常用編輯器、自動學習偏好與共同評測音檔。未執行實機 App 或 benchmark。

## 依據 vs 推測

| 依據 | 推測或待驗證 |
|---|---|
| Arion 有焦點與剪貼簿所有權檢查 | 可降低本地誤貼，須實機驗收 |
| 本地快取判斷以大小為主 | 部分下載可能被當成已快取 |
| Arion 有 bounded edit learning 與 undo | 長期準確率效益未知 |
| Arion 使用 Qwen speech.cpp | 不代表優於 Breeze 或原生辨識 |
| 本地刪除音檔早於判斷結果 | 救援是本地建議，不是已確認的 Arion 優勢 |

## 來源與驗證

- https://github.com/AstraFoundry/Arion
- 固定 commit 網址收錄於 HTML；本地 checkout 在 /tmp/typelessmlx-arion-review。
- 使用 git rev-parse、rg、nl、sed 與 cat 逐檔查閱。shell 使用 rtk。
- 本地既有變更：RecordingOverlay.swift、AGENTS.md、scripts/。未修改產品程式。
- QC 已核對關鍵程式。修正包括 Outcome=Unknown、ADR014 部分政策由 ADR043 修訂、既有評測與預設引擎。
