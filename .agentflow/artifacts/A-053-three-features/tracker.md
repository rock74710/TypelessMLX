# 追蹤：片語展開、情境感知、語音指令模式

目標: 依 [三項功能提案](../../../docs/explain/2026-12-19-three-features-proposal.html) 與 [design.md](design.md)，依序實作 A 片語展開、B 情境感知、C 語音指令模式。

整體狀態: 三個功能都已實作、通過離線檢查並完成一輪獨立審查。尚未實機驗證，也尚未實作 AC-8 的 Cmd+C 備援。

原因: 擁有者在 A-053 要求「開工前面的提案」。

完成數: 8 / 9

## Tasks

- [DONE] T-1 — 設計與追蹤契約

  成果: [design.md](design.md) 含 INV-1 至 INV-7、AC-1 至 AC-11、V-1 至 V-6 與最小性檢查。

  決定: 規劃路線 external（Claude Opus 5.5/medium 草稿 → GPT-6.2 Astra/low 挑戰與定案）。主持端更正一項：全面強制本機辨識超出授權，收窄為「只有 B 的欄位詞需要當次請求限於本機」，並轉為 Q-053-1。

- [DONE] T-2 — A 核心邏輯與儲存

  成果: `Snippet`、`SnippetValidationError`、`SnippetApplicationResult`、`SnippetExpander`、`SnippetStore`。整句比對忽略句末標點並忽略中文邊界確認；句中比對沿用 `VocabularyCorrector` 的最長優先與 ASCII 詞邊界。資料無法解碼時不展開、不改寫，並拒絕所有新增與編輯。

  路徑: `TypelessMLX/TextSupport/SnippetStore.swift`。

  驗收: AC-1、AC-2、AC-3；INV-3。已由 V-2 證明。

- [DONE] T-3 — A 接上聽寫流程

  成果: `prepareText` 先套用錯詞對照再比對片語；命中時整次輸出略過猶豫詞移除、`TextRefiner` 與標點預覽。翻譯、指令與錄音預覽不展開。

  路徑: `TypelessMLX/Sources/SnippetService.swift`、`HotkeyManager.swift`（`taskRole`、`prepareText`、`processText`）、`AppState.swift`（`enableSnippets`，預設開啟）。

  驗收: AC-2；INV-1、INV-3。熱鍵角色分派未實機驗證。

- [DONE] T-4 — A 設定頁

  成果: `ModelSettingsTab` 的「片語展開」區塊：總開關、清單、新增與編輯表單、驗證訊息、資料損壞提示。

  路徑: `TypelessMLX/Sources/SettingsView.swift`。

- [DONE] T-5 — B 隱私判斷、抽詞與本機限制

  成果: `ContextPrivacyPolicy.decide` 在任何 AX 呼叫之前判斷；`TextPaster.textBeforeCursor` 只讀游標前最多 600 個 UTF-16 單位，逾時 0.2 秒；`ContextReader` 在背景執行並在請求送出後拒收晚到結果。欄位詞只在新版路徑資產已安裝、或舊版路徑可強制本機時才送出；舊版強制本機失敗會自動改以詞典重試一次。

  路徑: `TypelessMLX/TextSupport/ContextTerms.swift`、`Sources/ContextReader.swift`、`Sources/TextPaster.swift`、`Sources/SpeechStreamer.swift`、`Sources/ModernSpeechTranscriber.swift`、`SpeechBackendPolicy/SpeechBackendPolicy.swift`。

  驗收: AC-4、AC-5、AC-6；INV-2、INV-4、INV-5。AC-5 的實機密碼欄位與排除清單、AC-6 的離線辨識仍未驗證。

  決定: 設計指定的 `NLTagger` 與 `NLTokenizer` 不可用。本機實測顯示 `NLTokenizer` 會略過整段繁體中文，`NLTagger` 的人名標記對中文姓名回傳空值。改用 `CFStringTokenizer`（`zh_TW`），並把單字漢字連段的 2 至 4 字結尾併成候選詞以取回姓名。審查同意此偏離，但指出候選詞含雜訊；已改為每段只取結尾視窗，不再取全部內部視窗。

- [DONE] T-6 — B 設定頁與排除清單

  成果: 「讀取游標前文字作為辨識提示」開關（預設關閉）、說明文字、排除清單編輯、還原預設清單。說明文字已依審查意見改為陳述實際取出的候選詞種類。

  路徑: `TypelessMLX/Sources/AppState.swift`、`SettingsView.swift`。

- [DONE] T-7 — C 語音指令模式

  成果: 第三個 `HotkeyRole`、`HotkeyDefinition` 的已佔用鍵碼集合、`CommandRewriter`（固定英文 instructions 與使用者資料分層）、`CommandResultValidator`、先存歷史再貼上的交付路徑、歷史「指令模式原文」與「還原原文」、選單列提示。

  路徑: `TypelessMLX/HotkeySupport/HotkeyDefinition.swift`、`TextSupport/CommandResultValidator.swift`、`Sources/CommandRewriter.swift`、`Sources/HotkeyManager.swift`、`Sources/TextPaster.swift`、`WorkflowSupport/DictationRecord.swift`、`Sources/SettingsView.swift`、`Sources/StatusBarController.swift`。

  驗收: AC-7、AC-9、AC-10、AC-11；INV-6、INV-7。AC-8 只達成一部分，見 T-9。真實改寫與實體按鍵未驗證。

- [DONE] T-8 — 檢查與獨立審查

  成果: `swift build -c release` 通過；七個離線測試執行檔全部通過；`./build-app.sh` 產生 App 與 DMG。獨立審查（Claude Opus 5.5/medium，fresh context，read-only，與定案者 Codex 不同家族）提出四項主要缺陷與多項次要項目，風險評為 mid。審查全文：[review-report.md](review-report.md)。初稿：[design-draft-claude.md](design-draft-claude.md)。

  處置: B1 現代路徑欄位詞未經本機證明、B2 強制本機失敗導致聽寫失敗、C1 驗證與貼上目標不同、C2 短原文跳過長度上限、C3 程式碼圍欄被剝除後放行、D1 預設關閉仍做同步 AX 呼叫、B3 註解與行為不符、B4 晚到讀取可回填詞表、A1 資料損壞時新增假成功、歷史滿出時的孤立錄音、失敗紀錄誤標「指令模式原文」、設定頁說明過窄、提示詞分層 — 全部已修正。保留為提案：逐鍵顯示佔用原因。

  未解決: AC-8 的 Cmd+C 備援（T-9）。

- [TODO] T-9 — C 的 Cmd+C 備援（AC-8 未完成部分）

  來源: 提案 C 節「取得與取代選取文字」的備援欄；design.md「第一道保護」第二段。

  現況: 目前 `AXSelectedText` 讀不到文字時直接拒絕執行並顯示原因，文件不受影響。備援需要保存並還原剪貼簿、比對 UTF-16 長度、再次確認目標，風險集中在剪貼簿競爭。

  下一步: 等 Q-053-2 的裁決。擁有者若選擇不做，改為修訂 design.md 的 AC-8 範圍。

## Recovery

更新時間: 2026-12-19。

目前項目: T-9 待擁有者裁決；其餘已完成。

最後已證明的結果: `swift build -c release`、七個離線測試執行檔、`./build-app.sh` 全部通過（本機，2026-12-19）。獨立審查的四項主要缺陷已修正並重跑全部測試。

阻擋項目: 無阻擋。Q-053-1（是否另案全面強制本機辨識）與 Q-053-2（是否實作 Cmd+C 備援）待答。

執行中的程序: 無。

預期路徑: 見各任務的「路徑」。

下一個安全動作: 等擁有者實機執行 design.md 的 V-5 與 V-6。擁有者回答 Q-053-2 後再處理 T-9。
