# STATUS

Project: typelessmlx

Notebook: .agentflow/devlog.md — root.

Current commit: 產品 e14a1c3；本輪只新增評估報告，未改程式.

Tests/scenarios: 本輪無測試；查證以官方模型說明頁與 Hugging Face API 檔案清單為據.

Configuration: ag.json — schema v8; validated for claude this round.

Proven: TEA-ASR-1.1 四組官方評測錯誤率低於 Breeze-ASR-25；本專案已支援 Qwen3-ASR 家族.

Open: TEA-ASR 速度、延遲、記憶體與實際 MLX 載入全部未實測；是否加成可選模型待使用者決定.

Next: 等使用者回答兩個問題後，再決定是否加模型與實測.

Artifacts: docs/explain/2026-11-05-tea-asr-11-evaluation.html.

Archived eras: none.

Streams: none.
---

# → Ask / A-001 (schsu)

+ godev 依升級計劃開發 /Users/schsu/Documents/Projects/speech/typelessmlx/docs/explain/2026-11-05-upgrade-plan.html

+ 前者

+ godev 繼續

+ 是

---

## [RUN-001] Event — 2026-11-05 10:54:06 +0800 (A-001)

- 已確認沿用目前分支，保留既有修改；不建立工作區。
- 採 full_pipeline。升級計劃是已授權的 A–E 範圍；涉及剪貼簿、任務生命週期與保存資料。
- 顧問 design_review 已啟動：gpt-6-astra / medium，原生子代理，只可寫設計報告。主代理負責決策、整合與驗證。
- 設定 away-gates: on。既有計劃已授權實作；設計與結果通過後繼續，不重複要求相同授權。
- explore：計劃已有行為預設，顧問確認目前整合位置。spike：尚無需獨立實驗的技術問題。security-scan：執行，檢查貼上與本機救援資料。learn：未要求，且無重複事故，略過。

## [RUN-002] Event — 2026-11-05 11:03:32 +0800 (A-001)

- 設計合約提交 906687e。顧問接受 R-1–R-5 與 INV-1–INV-6；Design Go 依 away-gates: on 成立。
- 已執行基準 release build 與既有四個可執行測試，全部通過。編譯有既有 CFString 指標警告。
- 已新增獨立剪貼簿、任務識別、舊歷史相容與救援清理測試。先觀察缺少模組的失敗，再實作；WorkflowTests 通過。
- models 與 gain_vocabulary 採原生子代理，coding 角色 gpt-6-luna / max；前者僅模型與 backend，後者僅音訊與文字核心。主代理負責 A/B、共用 UI 與整合。
- tracker 已驗證；目前修改位於其預期來源、測試與建置範圍。既有 Overlay 與 .gitignore 差異保留。
- 救援資料與貼上安全屬本輪必要界線。模型來源雜湊、麥克風實機及 60 段品質評測仍待驗證。

## [WIP-001] Checkpoint — 2026-11-05 11:03:32 +0800 (A-001)

- **Finished:** 設計合約、基準編譯、四個舊測試及 WorkflowTests。
- **Running now:** 模型與音訊／詞彙代理實作；主流程取消及救援整合。
- **Still to do:** 設定 UI、模型來源驗證、整合編譯與獨立審查。
- **Next work action:** 接上歷史救援與人工詞彙操作。
- **Checks:** [x] tracker.md | [x] devlog RUN | [x] scope matches tracker

## [RUN-003] Event — 2026-11-05 11:14:35 +0800 (A-001)

- A/B 已接入主流程與設定：Esc 取消、UUID 回呼檢查、120 秒辨識預算、歷史文字救援與錄音重試。
- Python 傳輸整合測試通過：重複回應、停止後重建、舊程序隔離、程序當機、逾時及晚到回應。測試使用自有假後端。
- backend 模型驗證 9 個測試通過。模型 Swift 整合仍由 models 代理完成；尚未稱整階段驗收通過。
- 整合編譯發現新標點驗證器的唯讀欄位錯誤，已通知原工作者修正；另要求拒絕插入負號、比例冒號與其他會改義的標點。
- 新增來源與測試仍符合 tracker 邊界；既有 Overlay 與 .gitignore 未改。遠端已 fetch；HEAD..origin/feat/apple-speech-transcriber 沒有新增提交。

## [WIP-002] Checkpoint — 2026-11-05 11:14:36 +0800 (A-001)

- **Finished:** A/B 主流程與 UI、Workflow 測試、Python 傳輸整合測試。
- **Running now:** 模型 Swift 整合、增益與詞彙測試。
- **Still to do:** 全部來源整合編譯、既有測試回歸、模型實際載入與獨立審查。
- **Next work action:** 接收工作者結果後修正編譯錯誤。
- **Checks:** [x] tracker.md | [x] devlog RUN | [x] scope matches tracker

## [RUN-004] Event — 2026-11-05 11:26:20 +0800 (A-001)

- D/E 工作者完成。主代理已讀報告並接入 API；增益使用全部聲道的 RMS，整理的逾時與父任務取消會立即回退。
- Workflow 測試增加自有 NSTextView，確認正確選取位置輸入，以及選取位置變更時阻擋。使用獨立剪貼簿，不發出系統按鍵。
- 已新增 scripts/test-upgrade.sh，集中執行 release build、六個 Swift 可執行測試、傳輸整合與 Python 模型測試。shell 語法檢查通過。
- 本機只有 Breeze 8-bit，沒有 FP16。模型工作者已確認量化來源雜湊與固定遠端相符，保留 8-bit 優先順序。
- 模型 Swift 介面仍在收尾；目前整合編譯尚未通過，不宣稱交付完成。
- tracker 驗證通過，已比對目前來源差異；變更位於預期範圍。Overlay 與 .gitignore 的既有修改保持原樣。

## [WIP-003] Checkpoint — 2026-11-05 11:26:20 +0800 (A-001)

- **Finished:** A/B/D/E 程式與 UI、獨立剪貼簿／自有編輯器測試、後端傳輸測試。
- **Running now:** C 模型狀態與準備介面收尾。
- **Still to do:** 最終 release 套件、實際 Breeze 載入、獨立安全與驗收審查、提交及推送。
- **Next work action:** 接收 C 的 CLI 與 Swift 介面後執行集中測試腳本。
- **Checks:** [x] tracker.md | [x] devlog RUN | [x] scope matches tracker

## [RUN-005] Event — 2026-11-05 13:37:23 +0800 (A-001)

- 延續 full_pipeline 與目前分支。實作已提交 de9644e；既有 Overlay、.gitignore、研究文件與圖示腳本未納入。
- 集中測試先重現模型驗證器缺少 sys 匯入，修正後 release build、八組 Swift 測試與十五個 Python 測試全部通過。
- 本機 Breeze 8-bit 準備指令回傳 ready；另直接執行實際 MLX loader，結果通過。沒有下載新模型。
- 獨立 QC upgrade_qc 已啟動，gpt-6.1-sol / low，原生工具。審查 de9644e，合併安全與驗收；共用權限，唯讀限制由指示提供，並非系統強制。
- 實機麥克風、常用 App 與 60 段語料仍未驗證；不宣稱辨識品質改善。

## [RUN-006] Event — 2026-11-05 13:38:46 +0800 (A-001)

- App 與 DMG 已建置並通過 Apple Development 簽章驗證；尚未安裝或啟動。
- QC 確認按住說話在模型準備期間放開按鍵，仍可能稍後開始錄音。此問題違反既有按住行為，屬 A-001 整合必要修正。
- hold_fix 已啟動，coding 角色 gpt-6-luna / max。只修 HotkeyManager、HotkeySupport 與對應測試；其他來源保持不動。
- tracker 已更新；來源仍在已授權範圍。完整審查等待修正後的最終提交。

## [WIP-004] Checkpoint — 2026-11-05 13:39:43 +0800 (A-001)

- **Finished:** 集中測試、本機 Breeze loader、App 與 DMG 簽署；第一輪 QC 完成。
- **Running now:** 按住模式的提早放開修正與回歸測試。
- **Still to do:** 修正驗證、原 QC 檢查最終提交、HTML 與 Git 交付。
- **Next work action:** 接收 hold_fix 結果，執行受影響測試與編譯。
- **Checks:** [x] tracker.md | [x] devlog RUN | [x] scope matches tracker

## [RUN-007] Event — 2026-11-05 13:42:32 +0800 (A-001)

- 第一輪安全與驗收報告已保存並提交 9987dbb。唯一阻擋是準備期間放開按鍵；其餘 Outcome 證據與 Minimality、Conformance 檢查保留。
- hold_fix 已先重現新增回歸測試失敗，目前正在執行修正後測試。主代理尚未接受其結果。
- 本輪不新增裝置中斷時的部分錄音救援。原計劃只承諾辨識失敗救援，此項另列提案。

## [RUN-008] Event — 2026-11-05 13:43:56 +0800 (A-001)

- 按住模式修正已提交 e14a1c3。主代理已讀取差異，執行 release HotkeySupport 通過；代理先紅後綠與 release build 證據保留。
- 最終 App 與 DMG 已重建，退出 0；簽章驗證通過。未安裝或啟動本次套件。
- 原 QC upgrade_qc 續查最終提交；只檢查新差異並沿用未受影響的完整安全與測試證據。

## [RUN-009] Event — 2026-11-05 13:48:41 +0800 (A-001)

- 程式及驗收報告已推送 origin/feat/apple-speech-transcriber，遠端提交 283be0e。
- Git pre-commit hook 阻擋在非預設分支提交根 ag.json。已依 hook 指示取消暫存，沒有略過 hook。
- 已詢問使用者是否允許本輪略過該 hook，提交根 ag.json 與 devlog；此選擇尚未收到答案。A-001 保持開啟，只剩紀錄交付。
- 若允許，先將設定納入最終來源並完成設定差異審查，再重試 closeout。若不允許，紀錄留本機，不宣稱完整 closeout 成功。

## [RUN-010] Event — 2026-11-05 14:14:23 +0800 (A-001)

- 使用者回答「是」，已授權本輪略過 pre-commit hook，提交根 ag.json 與 devlog。
- ag.json 已提交 b8db4b9；只在該次 Git 命令停用 hook，未更改永久設定。產品來源保持 e14a1c3。
- 原 QC 第三次且最後一次檢查設定與紀錄差異；沿用產品測試，不重跑未變更的實作。

## [RUN-011] Event — 2026-11-05 14:15:19 +0800 (A-001)

- 使用者已明確授權本輪略過根紀錄的 pre-commit hook。只在必要提交命令停用，永久設定不變。
- 產品來源保持 e14a1c3；設定與紀錄差異已由原 QC 檢查，最終來源 b8db4b9866426bba12eee7f81534e814ad06f372。
- 設定與交付差異審查 PASS，Outcome、Minimality、Conformance 皆通過。主代理已讀回報告，Result Go 沿用 away-gates: on；沒有重跑未變更產品的測試。

# ← Reply / A-001

* _2026-11-05 14:15:19 +0800 (gpt-6.1-sol/low)_

## [SUMMARY]

- A–E 程式完成，測試與獨立審查通過；實機及品質評測未完成。

- 已沿用原分支，保留既有修改。

- 已完成按住模式修正、簽署套件與交付紀錄。

- 已依授權提交根設定與 devlog。

## [FINAL REPORT]

1. 「godev 依升級計劃開發 /Users/schsu/Documents/Projects/speech/typelessmlx/docs/explain/2026-11-05-upgrade-plan.html」

   - 程式交付成功。最終實作 e14a1c3。常用 App、實機麥克風與 60 段語料未驗證，不宣稱辨識品質改善。

   - **Key Records — read these first**

     [升級實作紀錄](../docs/explain/2026-11-05-upgrade-result.html#result)：功能、套件、操作與限制。

     [最終獨立審查](artifacts/A-001-upgrade/acceptance-delivery.md)：修正已通過，三項驗收結論皆 PASS。

     [驗證紀錄](artifacts/A-001-upgrade/verification.md)：集中測試、模型載入及修正證據。

   - Release、八組 Swift 測試、十五個 Python 測試與本機 Breeze 8-bit 實際載入通過。最終 App 與 DMG 已重建並通過簽章驗證，尚未安裝。報告內較早的 DMG 待完成狀態，已由主代理實際建置結果補足。

2. 「前者」

   - 成功沿用 feat/apple-speech-transcriber。既有 Overlay、.gitignore、AGENTS.md、研究文件及圖示腳本保持原樣，未納入本輪提交。

3. 「godev 繼續」

   - 成功完成整合。修正模型驗證器缺少 sys 匯入，以及準備期間放開按住快捷鍵仍開始錄音。回歸測試先失敗再通過。

   - 我已核對差異、範圍、測試及審查證據。獨立審查採新上下文，共用主機權限，沒有系統強制唯讀。交付檢查另修正報告首行格式，其餘 bytes 保持相同。

4. 「是」

   - 已依本輪授權略過阻擋根紀錄的 pre-commit hook。只對必要的提交命令停用 hook，未更改永久設定。

## Questions (batched — each with a suggested default)

- None.


---

# → Ask / A-002 (schsu)

+ godev 請幫我評估一下TEA-ASR-1.1 ，看起來速度與品質都比breeze asr 25好

---

## [RUN-001] Event — 2026-11-05 17:52:37 +0800 (A-002)

- 採 direct 路線。本輪只做評估，沒有改任何程式或設定；既有的 Overlay、.gitignore 修改保持原樣，屬先前工作。
- 已查官方模型說明頁數字：四組測試 TEA-ASR-1.1 的混合錯誤率全部低於 Breeze-ASR-25，台灣中文那組 8.03 降到 3.58。
- 速度主張查不到來源。兩邊說明頁都沒有速度數字；TEA-ASR-1.1 是 20 億參數，不能假設更快。真正的速度候選是 780M 的 mini 版。
- 已檢查本專案後端：transcribe_server.py 已有 transcribe_qwen3 與 _load_qwen3，AppState.swift 已列 qwen3-asr-0.6b。TEA-ASR 同屬 Qwen3-ASR 家族，接入成本低。
- 已用 Hugging Face API 核對檔案清單：Maxkuo/TEA-ASR-1.1-mlx-q8 缺 preprocessor_config.json 與 generation_config.json，下載數 38、收藏 0，屬第三方轉檔。
- 本輪沒有下載或執行任何模型；速度、延遲與記憶體峰值全部未實測。

# ← Reply / A-002

* _2026-11-05 17:52:37 +0800 (claude-opus-5/low)_

## [SUMMARY]

- 品質部分你的判斷正確，速度部分查不到證據；建議先加成可選模型實測，不要直接換預設值。需要你決定要不要我動手。

## [FINAL REPORT]

1. 「godev 請幫我評估一下TEA-ASR-1.1 ，看起來速度與品質都比breeze asr 25好」

   - 評估完成。本輪沒有修改任何程式或設定。

   - **品質：正確。** 官方說明頁的四組測試，TEA-ASR-1.1 的混合錯誤率全部低於 Breeze-ASR-25。台灣中文日常語音那組從 8.03 降到 3.58，錯字量大約只剩四成五。連 780M 的 mini 版也四組全贏。

   - **速度：查不到證據。** TEA-ASR-1.1 與 Breeze-ASR-25 的說明頁都沒有提供速度或延遲數字。TEA-ASR-1.1 有 20 億參數，比 Breeze 的約 15 億更大，不能假設它更快。若要追求速度，真正的候選是 780M 的 TEA-ASR-1.1-mini。

   - **接入成本低。** 本專案後端已支援同家族的 Qwen3-ASR：`backend/transcribe_server.py` 已有 `transcribe_qwen3` 與 `_load_qwen3`，`TypelessMLX/Sources/AppState.swift` 已列 `qwen3-asr-0.6b`。加 TEA-ASR 主要是加模型來源與清單項目，不需要新框架。

   - **三個要注意的風險。** 一是必須過濾輸出中看不見的私用區字元（U+E000 到 U+F8FF），漏掉會夾帶垃圾字元。二是唯一現成的 MLX 版本 `Maxkuo/TEA-ASR-1.1-mlx-q8` 缺 `preprocessor_config.json` 與 `generation_config.json`，能否被 `mlx_audio.stt` 載入必須實測。三是該版本下載數 38、收藏 0、非原作者發布，信任度低。

   - **建議：分兩步。** 先把 TEA-ASR-1.1 與 mini 加成可選模型，用你自己的 20 到 30 段語料同時量正確率、延遲與記憶體，再依結果決定預設值。

   - **未驗證。** 本輪沒有下載或執行 TEA-ASR-1.1，所有品質數字來自模型作者自己的評測；速度、延遲、記憶體與實際載入全部未測。我自己核對了報告內的每個數字與檔案清單來源。

   - **Key Records — read these first**

     [TEA-ASR-1.1 評估報告](../docs/explain/2026-11-05-tea-asr-11-evaluation.html)：完整比較表、四個風險、兩種模型來源選項與建議步驟。

## Questions (batched — each with a suggested default)

1. 要不要我把 TEA-ASR-1.1 與 TEA-ASR-1.1-mini 加成可選模型，並做一次實測比較？

   - Suggested default: 要，但只加成可選模型，預設值仍保留 Breeze-ASR-25。

   - ans:

2. 模型來源要用現成的第三方 MLX 版本，還是比照 Breeze 從原廠權重自己轉換量化？

   - Suggested default: 自己轉換量化，來源才是原作者，而且 mini 版也做得出來。

   - ans:

---

# → Ask / A-003 (schsu)

+ 1. 你試著提交 2. 可以，沒第三方就自己量化
