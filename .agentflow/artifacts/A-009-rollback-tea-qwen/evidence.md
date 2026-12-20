# A-009 回合證據

## 範圍

- 筆記本：`.agentflow/devlog.md`（root），Ask A-009。
- 分支 `feat/apple-speech-transcriber`，HEAD `0351b1e`，工作樹未提交。
- 審查的任務補丁：[code.diff](code.diff)。排除擁有者既有未提交工作（`TypelessMLX/Sources/RecordingOverlay.swift`、`.gitignore`、`AGENTS.md`、`docs/explain/*`、`logs/*`、`scripts/generate-icon.swift`）。

## 檢查

- `./scripts/test-upgrade.sh` 全綠：`swift build -c release` 0 errors、6 個 Swift 測試執行檔、WhisperBridge 整合測試、ModelReadiness Swift／Python 契約測試、backend 15 個 Python unittest（專案 venv）。
- `./build-app.sh --install` 成功兩次，第二次已含審查後的 backend 修正；`/Applications/TypelessMLX.app/Contents/Resources/backend/transcribe_server.py` 已含新錯誤訊息。
- 獨立審查：外部路由 `codex exec`，requested `gpt-6-astra` / `model_reasoning_effort=low`（來源 `.agentflow/ag.json` 的 `pipeline-roles.acceptance: better` → `model-family.openai.better`），`--sandbox read-only`，exit 0。原始回應見 [review-report.md](review-report.md)，指派見 [review-brief.txt](review-brief.txt)。
- 審查判定：Outcome／Minimality／Conformance 無阻擋缺陷，風險 low。
- 不變式：專案沒有 `.agentflow/sys-invariants.md`，也沒有其他經認定的正式契約文件；本回合無已接受的持久保證可升級，故未建立登錄檔。本輪無 design／tracker，因此無 INV／AC ID 可核對。
- 審查者未重跑主持端的編譯／測試／安裝，只做唯讀比對；其亦未驗證強制終止後是否殘留下載程序或快取。

## 發現

- README 致謝仍寫「Qwen3-ASR 支援」→ 已改為「MLX 音訊推理」。
- `transcribe_server.py` 的 `require_ready_model_path()` 仍硬編碼 `qwen3-asr-0.6b`，manifest 項目移除後只會丟出「找不到規格」的錯誤 → 已改為明確拒絕 qwen3 並說明原因。
- 決定保留 `transcribe_server.py` 的通用 qwen3 推理程式（`_load_qwen3`、`transcribe_qwen3`）。理由：已無任何可選模型是 `modelType == "qwen3"`，該路徑從 App 無法觸發；刪除會超出擁有者要求並移除仍有測試覆蓋的能力。審查者同意不需擴大刪除。
- 設定遷移：Agentflow v8 → schema 13，`ag.json` 由 repo 根目錄移到 `.agentflow/ag.json`。原始位元組備份在 `~/.aglite-backups/76C59A8B-88F3-43C2-A65D-1A0043D2B2FE/ag.json.orig`，遷移前 SHA-256 `8b5d900866dbe809b4c18f3386d81feae0b4a7e494cc9ab1482f174e4629e002`（與遷移前的根目錄 `ag.json` 相同）。
- 遷移退場的舊設定：`away-gates`（擁有者選擇 gate-design／gate-tracker 皆 off，見 devlog Q-009-1）、`allowed-worker`（完整集合）、`review-policy: prefer-independent`、`cli-provider`、`allow-ag`、`streams`、`auto-reply`、`notebook-ownership`、`large-work-minutes`、`git-timeout-ms`、`completion-cleanup`、`completion-cleanup-interval-days`。這些舊控制在目前版本沒有對應項，行為改由目前的關卡與擁有者專屬邊界決定。
- `auto-push` 在 v8 沒有對應設定，依擁有者既有規則「未經要求不得 push」寫成 `off`。
- 沒有 Agentflow stop-hook 或 devlog-guard 整合：`.claude/settings.json`、`.codex/hooks.json` 與有效的 Git pre-commit 都不存在，無須退場處理。

## 續接

- 本回合工作已完成並通過審查；無未完成的執行動作。
- 待擁有者實機確認：在設定視窗確認模型清單只剩 macOS 原生語音辨識、Breeze-ASR-25 8-bit 與三個 Whisper 選項。
