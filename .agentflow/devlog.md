# STATUS

專案: TypelessCoreAI

筆記本: .agentflow/devlog.md — root.

工作目錄: /Users/schsu/Documents/Projects/speech/typelesscoreai

分支: feat/apple-speech-transcriber

目前工作: A-026 已發布 TypelessCoreAI 1.1.0。待回答 Q-026-1（本機 origin 走向）與 Q-026-2（build-app.sh 清理複本）。

已驗證: Release v1.1.0 為 Latest，標籤指向 d0f71e6，DMG 為重建版本。六個測試執行檔與 release 建置通過。輔助使用授權已生效（日誌 20:14:57 貼上成功）。

下一步: 依 Q-026-1、Q-026-2 回答處理 origin 與建置腳本；LINE 再次確認分支仍待實機觸發。

封存紀錄: .agentflow/devlog.archive.md（A-001 至 A-008）。
---

# → Ask / A-009 (schsu)

+ godev 目前版本需要回滾回沒有tea-asr-11的版本，也要刪掉Qwen3-asr-0.6b

+ 全部三個都移除（tea-asr-11、tea-asr-11-mini、tea-asr-11-q5）

+ 是，一併刪除磁碟檔

+ 保留目前未提交的變更，直接在上面改

## 開放問題

1. [Q-009-1] Agentflow 設定需要從 v8 遷移到目前版本（schema 13）。舊設定裡的 `away-gates: on` 已經退場，現在改由 `gate-design` 與 `gate-tracker` 兩個關卡取代，但新關卡的範圍更廣：`gate-design` on 會要求每次實作前先存設計並取得你的核可；`gate-tracker` on 會要求最終交付前先取得你對已檢查結果的核可。你要採用哪一種？

   - 建議預設：兩個都設 off（採用目前政策）。你原本的 away-gates 只擋「重大工作」，直接換成 on 會讓每一輪都多兩道人工核可，拖慢節奏；你平常也都在線上可以隨時糾正。
   - ans:

   - 封鎖範圍：設定遷移的最後一步（寫入 .agentflow/ag.json）。其餘程式碼工作不受影響。

---

## [RUN-001] 事件 — 2026-11-16 21:05:00 +0800 (A-009)

- 設定已從 Agentflow v8 遷移到 schema 13，`ag.json` 從 repo 根目錄移到 `.agentflow/ag.json`；原始位元組備份路徑與退場設定清單見 [evidence.md](artifacts/A-009-rollback-tea-qwen/evidence.md)。
- 擁有者回答 Q-009-1：`gate-design` 與 `gate-tracker` 都設 off。
- 專案沒有 Agentflow 的 stop-hook／devlog-guard 整合，無須退場；root `AGENTS.md` 已補上啟動與共用規則指引。

## [RUN-002] 事件 — 2026-11-16 21:10:00 +0800 (A-009)

- TEA-ASR-1.1 三個選項以還原兩個程式碼提交（`ce5b0b0`、`c127ef0`）的方式移除，`.agentflow/` 紀錄與 `docs/explain/*.html` 保留為歷史。
- `qwen3-asr-0.6b` 另外從 `AppState.swift`、`backend/model_manifest.json`、`backend/test_model_validation.py` 與 `README.md` 移除。
- 新增一次性修復：持久化的 `selectedModelID` 若已不存在，初始化時改回 `macos-speech`。
- 磁碟上唯一一組 TEA 權重 `~/.local/share/typelessmlx/experiments/A-004-q5`（2.4G）依擁有者授權永久刪除。

## [RUN-003] 事件 — 2026-11-16 21:16:00 +0800 (A-009)

- `./scripts/test-upgrade.sh` 全綠；`./build-app.sh --install` 已安裝並啟動 `/Applications/TypelessMLX.app`。
- 獨立審查（`codex exec`，read-only）判定風險 low、無阻擋缺陷，提出兩項非阻擋發現；兩項都已修正並重跑 backend 測試與重新安裝。

---

# → 回覆 / A-009

* _2026-11-16 21:18:00 +0800_

## [摘要]

- TEA-ASR-1.1 的三個選項與 Qwen3-ASR-0.6B 都已從 App、manifest 與說明文件移除，磁碟上 2.4G 的 TEA 權重也已刪除；新版已安裝。

## [最終報告]

1. "godev 目前版本需要回滾回沒有tea-asr-11的版本，也要刪掉Qwen3-asr-0.6b"

   - 現在設定視窗只剩五個模型：macOS 原生語音辨識、Breeze-ASR-25 8-bit、Whisper Large v3／Medium／Small。
   - TEA 的移除方式是還原兩個唯一帶程式碼的提交（`ce5b0b0`、`c127ef0`），因此 `ModelReadiness.swift`、`SettingsView.swift`、`backend/transcribe_server.py`、`backend/model_validation.py` 都回到加入 TEA 之前的狀態。LINE 貼上修正（`e1ee390`）在後面，完全保留。
   - `.agentflow/` 的歷史紀錄與 `docs/explain/*.html` 的說明文件刻意保留，只刪掉指向已移除模型的 `scripts/benchmark-tea-q5.py` 與 `scripts/probe-tea-asr.py`。
   - `qwen3-asr-0.6b` 是 TEA 之前就有的選項，另外手動移除：`AppState.swift` 的模型清單、`backend/model_manifest.json`、`backend/test_model_validation.py` 的模型清單，以及 `README.md` 的功能列表、模型大小表、快速開始說明與 FAQ。
   - 新增一次性修復：若你之前選的是被移除的模型，`selectedModelID` 會在啟動時改回 `macos-speech`。沒有這個修復，設定清單會顯示沒有任何選項被選中。
   - 保留的部分：`backend/transcribe_server.py` 的通用 qwen3 推理程式沒有刪。原因是已經沒有任何可選模型是 `modelType == "qwen3"`，這條路徑從 App 無法觸發，刪掉會超出你的要求並移除仍有測試的能力。依審查建議，該入口已改成明確拒絕並說明「此版本沒有 qwen3 模型」。
   - 磁碟：唯一存在的 TEA 權重是 `~/.local/share/typelessmlx/experiments/A-004-q5`（tea-asr-11 與 tea-asr-11-mini，共 2.4G），已依你的授權永久刪除。`Qwen3-ASR-0.6B` 與 `tea-asr-11-mlx-q5` 本機檔本來就不存在，HuggingFace cache 也沒有對應項目。
   - 證據：`./scripts/test-upgrade.sh` 全綠（swift build 0 errors、6 個 Swift 測試執行檔、WhisperBridge 與 ModelReadiness 契約測試、backend 15 個 Python unittest）；`./build-app.sh --install` 已安裝並啟動 `/Applications/TypelessMLX.app`。獨立審查判定風險 low、無阻擋缺陷，報告見 [review-report.md](artifacts/A-009-rollback-tea-qwen/review-report.md)，完整檢查紀錄見 [evidence.md](artifacts/A-009-rollback-tea-qwen/evidence.md)。
   - 限制：審查者提出，強制終止 App 後是否殘留下載程序或其他快取，本次沒有驗證；因此不宣稱所有相關權重都已清除。請在設定視窗確認一次模型清單。
   - 工作紀錄：[2026-11-16-rollback-tea-qwen.md](../logs/2026-11-16-rollback-tea-qwen.md)。

2. "保留目前未提交的變更，直接在上面改"

   - 你既有的未提交工作（`TypelessMLX/Sources/RecordingOverlay.swift`、`.gitignore`、`docs/explain/` 兩份 HTML、`logs/2026-11-05-arion-comparison.md`、`scripts/generate-icon.swift`）都沒有動，也排除在本次審查範圍外。
   - 交付時分成兩個提交：本次回滾的任務提交，以及你自己編輯的獨立提交。依你的規則沒有 push。

## 設定遷移通知

- Agentflow 設定已從 v8 遷移到 schema 13，位置由 repo 根目錄的 `ag.json` 改為 `.agentflow/ag.json`。這是這個版本對所有專案的正式位置。
- 依你對 Q-009-1 的回答，`gate-design` 與 `gate-tracker` 都是 off，因此工作節奏不變。
- `auto-push` 寫成 `off`，對應你「未經要求不得 push」的既有規則；新版的預設值是 on，所以這裡明確寫下來。
- 退場的舊設定與原始位元組備份路徑列在 [evidence.md](artifacts/A-009-rollback-tea-qwen/evidence.md)。這些舊控制在新版沒有對應項。

## 問題（成批 — 每題附建議預設值）

- 無。


---

# → 詢問 / A-010 (schsu)

+ godev 評估看看能不能升級到coreai 架構

# → 回覆 / A-010

* _2026-11-29 22:31:53 +0800_

1. 「godev 評估看看能不能升級到coreai 架構」

   [Core AI 升級評估](../docs/explain/2026-11-29-core-ai-feasibility.html)。可加入 macOS 27 的可選後端。本機已驗證弱連結，Breeze 轉檔與辨識品質仍待實測。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-011 (schsu)

+ godev 試做看看

+ 作者是schsu rock74710@gmail.com ，試做core ai架構

## [RUN-001] 事件 — 2026-11-29 22:54:02 +0800 (A-011)

- 本機 Git 作者已設定。上一輪評估與紀錄已提交為 `86df93e`。
- 已備妥獨立 Breeze 匯出與 Swift 辨識補丁。PyTorch、Breeze 權重及 SwiftPM 相依套件下載中斷，無法完成推論。

# → 回覆 / A-011

* _2026-11-29 22:54:02 +0800_

1. 「godev 試做看看」

   本輪依後續指示試做 Core AI。

2. 「作者是schsu [電子郵件略] ，試做core ai架構」

   [Core AI 原型與重現步驟](../docs/explain/2026-11-29-core-ai-prototype.html)。原型採獨立 CLI。Swift 已讀取中文音檔並產生 Breeze 所需形狀的特徵值。

   審查判定為中風險。完整模型匯出、SwiftPM 建置和實際辨識尚未驗證。特徵形狀正確，與 Hugging Face 的數值一致性仍待比對。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-012 (schsu)

+ godev 做到完成

## [RUN-001] 事件 — 2026-11-30 09:06:36 +0800 (A-012)

- SwiftPM 已建置 Core AI 語音辨識工具。模型權重仍在下載。
- 已保留原型目錄 `/tmp/typeless-coreai-1`。下載完成後，將匯出模型並執行中文辨識。

## [WIP-001] 檢查點 — 2026-11-30 09:08:06 +0800 (A-012)

- **已完成：** SwiftPM 建置與音訊前處理比對。
- **執行中：** 正在下載匯出套件與 Breeze 權重。暫存權重位於 `/tmp/typeless-breeze-original/model.safetensors.part`。
- **待完成：** 匯出 `.aimodel` 並驗證中文辨識。
- **下一步：** 驗證下載檔案，再執行匯出。

## [RUN-002] 事件 — 2026-11-30 09:19:09 +0800 (A-012)

- 已保存完整 Breeze FP16 模型。原型已用保存後的模型完成中文轉錄。

# → 回覆 / A-012

* _2026-11-30 09:19:09 +0800_

1. 「godev 做到完成」

   已完成 Breeze Core AI 命令列原型的端到端驗證。[結果與重現步驟](../docs/explain/2026-11-30-breeze-core-ai-validation.html)。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-013 (schsu)

+ 那直接完成

## [RUN-001] 事件 — 2026-11-30 10:50:19 +0800 (A-013)

- Core AI 已接入 App。已完成中文辨識、取消與解碼上限測試。
- 1.0.3 已備份。1.1.0 啟動後發現 Python 快取會改動已簽章的套件。已修正，正在重建。

## [RUN-002] 事件 — 2026-11-30 10:53:15 +0800 (A-013)

- 已安裝並啟動 TypelessMLX 1.1.0。已保存舊版及新版 DMG。
- Python 後端啟動後，App 套件仍通過簽章驗證。

# → 回覆 / A-013

* _2026-11-30 10:53:15 +0800_

1. 「那直接完成」

   TypelessMLX 1.1.0 已安裝並啟動。請在「設定 → 模型」選擇 `breeze-asr-25-coreai`。[使用方式與驗證結果](../docs/explain/2026-11-30-typelessmlx-coreai-upgrade.html)。

   中風險。新增辨識程序會影響錄音後的處理。已用中文音檔驗證該程序。實體麥克風、快捷鍵與目標 App 貼上仍待連測。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-014 (schsu)

+ godev 目前專案還會有需要python的部份嗎？

# → 回覆 / A-014

* _2026-11-30 10:58:15 +0800_

1. 「godev 目前專案還會有需要python的部份嗎？」

   [TypelessMLX 的 Python 相依性](../docs/explain/2026-11-30-python-dependencies.html)。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-015 (schsu)

+ Breeze-ASR-25 MLX、Whisper Large v3、Medium、Small 都刪掉，目前不再相容MLX，名稱也換成TypelessCoreAI

## [RUN-001] 事件 — 2026-11-30 11:04:27 +0800 (A-015)

- 已移除 MLX 模型及 Python 執行路徑。App 與打包品改用 TypelessCoreAI 名稱。保留 bundle ID 和資料路徑，沿用既有偏好設定與 Core AI 模型。

# → 回覆 / A-015

* _2026-11-30 11:06:13 +0800_

1. 「Breeze-ASR-25 MLX、Whisper Large v3、Medium、Small 都刪掉，目前不再相容MLX，名稱也換成TypelessCoreAI」

   [TypelessCoreAI 變更說明](../docs/explain/2026-11-30-typelesscoreai.html)。已產生簽署的 App 和 DMG。

   中風險。變更涉及啟動與引擎切換。已驗證套件和 Core AI 中文音檔辨識。未重新安裝或用實體麥克風測試。工作目錄的打包品包含既有的浮動指示器變更。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-016 (schsu)

+ 可以改成直接讓使用者下載嗎？

## [RUN-001] 事件 — 2026-11-30 11:27:04 +0800 (A-016)

- 模型設定已加入下載。App 會從固定的 Hugging Face 版本取得缺少的檔案，並驗證 SHA-256。

# → 回覆 / A-016

* _2026-11-30 11:28:44 +0800_

1. 「可以改成直接讓使用者下載嗎？」

   [模型下載步驟](../docs/explain/2026-11-30-typelesscoreai-model-download.html)。新版可在模型設定下載。

   中風險。安裝約 2.9 GiB 的模型與 tokenizer。完整下載使用本機 HTTP 測試，Hugging Face 實測涵蓋補下載。新版 DMG 已建置，GitHub 草稿尚未更新。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-017 (schsu)

+ 1跟2都要

# → 回覆 / A-017

* _2026-11-30 13:50:05 +0800_

1. 「1跟2都要」

   [發行與實機驗證](../docs/explain/2026-11-30-typelesscoreai-release-qc.html)。GitHub 草稿已有新版 DMG。實機錄音與 Breeze 辨識已確認。LINE 貼上待回報。

## 問題（成批 — 每題附建議預設值）

### Q-017-1

請用測試聊天室的 LINE 輸入框試一次右 Option 聽寫。停止錄音後，請維持 LINE 焦點約 35 秒。文字有出現在輸入框嗎？

建議回覆「有」或「沒有」。收到結果後，會對照同一次操作的日誌。

- ans:

---

# → 詢問 / A-018 (schsu)

+ 目前line 這邊又卡住了

# → 回覆 / A-018

* _2026-11-30 13:51:47 +0800_

1. 「目前line 這邊又卡住了」

   Q-017-1 已重測。Breeze 約 30 秒後產生文字。App 無法確認輸入目標，略過貼上並回到待機。[LINE 重測結果](../docs/explain/2026-11-30-line-dictation-stall.html)。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-019 (schsu)

+ 請不要消極這樣處理，找出問題，然後解決他

# → 回覆 / A-019

* _2026-11-30 14:05:08 +0800_

1. 「請不要消極這樣處理，找出問題，然後解決他」

   已編譯診斷版。Mac 登入畫面阻擋 LINE 實測，簽章等待期間已停止安裝。[診斷紀錄](../docs/explain/2026-11-30-line-dictation-stall.html)。

## 問題（成批 — 每題附建議預設值）

### Q-019-1

請解鎖 Mac 並點選 LINE 測試聊天的輸入框。回覆「已解鎖」後，可繼續讀取焦點資料。

- ans:

---

# → 詢問 / A-020 (schsu)

+ 已解鎖

+ 已測，文字沒有出現

+ 切回後沒有出現

+ 已允許

+ 看見提示但沒有出現

+ 另外是現在辨識速度很慢，也要找原因。完全比不上之前的mlx版本

+ 文字有出現

+ 我覺得很大的問題速度太慢呢

# → 回覆 / A-020

* _2026-11-30 15:08:10 +0800_

1. 「已解鎖」

   LINE 修正版已安裝。實機確認切回原輸入框後文字有出現。再次按鍵確認分支通過流程測試，仍待實機觸發。[LINE 修復紀錄](../docs/explain/2026-11-30-line-dictation-stall.html)。

2. 「另外是現在辨識速度很慢，也要找原因。完全比不上之前的mlx版本」

   Core AI 固定用 CPU 跑單體模型，解碼沒有鍵值快取。GPU 隔離試驗未完成模型準備。[辨識速度調查](../docs/explain/2026-11-30-coreai-mlx-latency.html)。

3. 「我覺得很大的問題速度太慢呢」

   同音檔 Core AI 約 33 秒，舊 MLX 暖機後約 0.7 秒。這次已定位耗時，Core AI 尚未提速。現有設定可選原生 macOS 辨識。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-021 (schsu)

+ 提速

## [RUN-001] 事件 — 2026-11-30 17:11:13 +0800 (A-021)

- 拆分模型已在本機匯出。App 可在兩個資產備齊時使用拆分模型。

## [WIP-001] 進度 — 2026-11-30 17:11:13 +0800 (A-021)

- 正在比對同一中文音檔的單體模型與拆分模型。下一步是走 App 的辨識入口。

# → 回覆 / A-021

* _2026-11-30 17:12:27 +0800_

1. 「提速」

   已改用拆分模型重用編碼結果。相同中文音檔從 79.42 秒降至 6.97 秒。首次準備模型耗時 11.23 秒。系統已安裝的 App 尚未更新。[提速說明](../docs/explain/2026-11-30-coreai-split-speedup.html)

   風險為中等。完整但損壞的資產會使拆分模型辨識失敗。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-022 (schsu)

+ 詢問claude code 有可能達到mlx時的速度嗎？

# → 回覆 / A-022

* _2026-11-30 17:28:45 +0800_

1. 「詢問claude code 有可能達到mlx時的速度嗎？」

   Claude Code 認為有可能。現有量測不足以證明能到 0.7 秒。先用同一音檔與計時範圍比較，之後評估硬體加速與解碼快取。[Claude Code 評估](../docs/explain/2026-11-30-coreai-mlx-parity-claude.html)

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-023 (schsu)

+ 再想辦法最佳化目前的速度，可以與claude code討論直到超越mlx的版本

## [RUN-001] 事件 — 2026-11-30 19:15:20 +0800 (A-023)

- App 已接上常駐 GPU helper。超時和長錄音會使用完整模型。

# → 回覆 / A-023

* _2026-11-30 19:15:20 +0800_

1. 「再想辦法最佳化目前的速度，可以與claude code討論直到超越mlx的版本」

   六段合成音檔均比舊 MLX 快。GPU 快速模式的暖機中位數為 0.331 至 0.795 秒。輸出文字相同。[效能說明](../docs/explain/2026-11-30-breeze-coreai-faster-than-mlx.html)

   中風險。15 秒視窗可能改變其他錄音的轉寫。新版已打包，系統 App 尚未替換。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-024 (schsu)

+ 先幫我更新

# → 回覆 / A-024

* _2026-11-30 19:18:05 +0800_

1. 「先幫我更新」

   已更新並啟動 TypelessCoreAI 1.1.0。安裝版簽章通過驗證，GPU helper 已啟動。舊版備份位於 `~/.local/share/typelessmlx/app-backups/update.CJDbDu/TypelessCoreAI.app`。

## 問題（成批 — 每題附建議預設值）

- 無。

---

# → 詢問 / A-025 (schsu)

+ godev 目前還是加不進mac的授權

## [RUN-001] 事件 — 2026-11-30 20:11:50 +0800 (A-025)

- 找到主因：14 個 App 複本共用 Bundle ID `com.typelessmlx.app`。macOS 的權限紀錄以 Bundle ID 為鍵值，複本過多使系統設定無法決定授權對象。

- 已把 `/Applications` 的兩個隱藏備份與 `build/`、`.build/` 的 13 個複本移到 `~/.local/share/typelessmlx/app-backups/dedup-20261130-201004/`，並加上 `.metadata_never_index`。檔案未刪除。

- 已退出掛載中的 `/Volumes/TypelessCoreAI`，清除系統登錄的舊路徑，重新登錄 `/Applications/TypelessCoreAI.app`，並重設輔助使用紀錄。

- 簽章、指定需求、Info.plist 與沙盒設定均正常，不是失敗原因。

# → 回覆 / A-025

* _2026-11-30 20:11:50 +0800_

1. 「godev 目前還是加不進mac的授權」

   主因是同一個 Bundle ID 有 14 個 App 複本。已清到只剩 `/Applications/TypelessCoreAI.app` 一個，並重設權限紀錄與重新啟動 App。[原因與處理](../docs/explain/2026-11-30-accessibility-duplicate-bundles.html)

   尚未證實已修好。重設後日誌仍是 `ax=false`，因為授權需要你本人在系統提示或系統設定確認。「輔助使用」頁面已開啟。

   後續風險：`build-app.sh` 每次編譯都會再產生相同 Bundle ID 的複本，問題可能復發。

## 問題（成批 — 每題附建議預設值）

- Q-025-1：在已開啟的「輔助使用」清單把 TypelessCoreAI 打開（或按「＋」選 `/Applications/TypelessCoreAI.app`）之後，開關有留住嗎？被卡住的工作是驗證 `ax=true`。

  建議預設值：先試清單開關；無效再從選單列選「⚠️ 輔助使用：未授權」讓 App 主動請求。

  - ans:

- Q-025-2：要不要修改 `build-app.sh`，讓它清理舊的 `build/` App 複本或改用測試專用 Bundle ID，避免同一問題復發？

  建議預設值：要——編譯前清理 `build/` 內的舊 App 複本。

  - ans:

---

# → 詢問 / A-026 (schsu)

+ 這個版本可以了，請發去github

+ 要記得最後這個更新是做了什麼事，才變那麼快？

+ 我目前有typelessCoreAI的repo呢

+ 你先上去看一下

+ 先不公證，Release 寫明繞過步驟

+ 再累一個 squash commit（建議）

## [RUN-001] 事件 — 2026-11-30 20:26:18 +0800 (A-026)

- Q-025-1 已由實機行為解決。日誌 20:14:57 顯示 `Delivery: sent, chars=25`，輔助使用授權生效。

- 六個測試執行檔全部通過。release 建置通過。

- 已提交先前未提交的 LINE 貼上修正與工作流程設定，本機工作樹乾淨。

- 已查看 rock74710/TypelessCoreAI：main 只有 2 個清晨的 squash commit，草稿 Release v1.1.0 的 DMG 是 03:13 的舊版，不含提速與 LINE 修正。因此重建 DMG。

- 已依指示以一個 squash commit 推上 main（d0f71e6），建立並推送 v1.1.0 標籤，替換 Release 資產並發布。Release 說明寫入繞過 Gatekeeper 的步驟。

- 已在 README 新增「辨識速度」章節，記錄提速的三項改動。本機與公開 repo 內容一致。

- 建置會在 `build/` 重新產生相同 Bundle ID 的 App 複本。已移除該複本並重新登錄 /Applications 版本，避免輔助使用授權再次失效。

# → 回覆 / A-026

* _2026-11-30 20:26:18 +0800_

1. 「這個版本可以了，請發去github」

   已發布至 https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.1.0 。狀態為 Latest，非草稿。

   main 新增一個 squash commit `d0f71e6`，v1.1.0 標籤指向同一個 commit。Release 附上重建的 `TypelessCoreAI-1.1.0.dmg`（4,976,118 bytes）與 SHA-256 檔。原草稿的舊 DMG 已替換。

   DMG 未公證，Release 說明已寫明按住 Control 開啟的繞過步驟。

2. 「要記得最後這個更新是做了什麼事，才變那麼快？」

   三項改動，從約 33 秒降到 1 秒以內：拆分模型讓解碼重用同一份編碼結果（79.4 → 7.0 秒）；常駐 GPU helper 讓模型留在記憶體內；15 秒固定視窗加鍵值快取，固定輸入形狀讓 GPU 可排程並縮小編碼範圍。

   已寫入 README 的「辨識速度」章節與 Release 說明，兩處都在公開 repo 內。[實測數據](../docs/explain/2026-11-30-breeze-coreai-faster-than-mlx.html)

3. 「我目前有typelessCoreAI的repo呢」「你先上去看一下」

   該 repo 的 main 與本機 29 個 commit 沒有共同祖先，草稿 Release 的 DMG 是舊版。依你選的做法只累加一個 squash commit，未動既有歷史。

## 問題（成批 — 每題附建議預設值）

- Q-026-1：本機 origin 仍指向舊的 rock74710/TypelessMLX，且落後 31 個 commit 未推送。要怎麼處理？

  建議預設值：把 origin 改指向 TypelessCoreAI，TypelessMLX 保留為舊版下載點不再更新。

  - ans:

- Q-026-2（承 Q-025-2）：要不要修改 `build-app.sh`，在建置後自動清除 `build/` 內的 App 複本，避免輔助使用授權再次失效？

  建議預設值：要——建置產出 DMG 後移除 `build/` 內的 App 複本並取消系統登錄。

  - ans:

---

# → 詢問 / A-027 (schsu)

+
