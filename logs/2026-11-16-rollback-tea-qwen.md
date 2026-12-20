# 2026-11-16 回滾 TEA-ASR-1.1 並移除 Qwen3-ASR-0.6B

## 做了什麼

把模型清單回到加入 TEA-ASR-1.1 之前的狀態，並額外移除本來就存在的 `qwen3-asr-0.6b` 選項。
設定視窗現在只剩 macOS 原生語音辨識、Breeze-ASR-25 8-bit 與三個 Whisper 選項。
磁碟上唯一一組 TEA 權重（2.4G）依擁有者授權永久刪除，並重新編譯安裝 App。

## 變更的檔案

- `TypelessMLX/Sources/{AppState,ModelReadiness,SettingsView}.swift`、`TypelessMLX/Tests/ModelReadiness/main.swift`：TEA 相關程式碼回到前一版；`AppState` 另外移除 qwen3 選項並加入持久化選擇的一次性修復。
- `backend/{model_manifest.json,model_validation.py,transcribe_server.py,test_model_validation.py}`：移除 TEA 與 qwen3 模型規格；qwen3 readiness 入口改為明確拒絕。
- 刪除 `backend/test_tea_{asr,q5}_support.py`、`scripts/{benchmark-tea-q5,probe-tea-asr}.py`。
- `README.md`：移除 Qwen3-ASR 的功能列表、模型大小表、說明與 FAQ 段落。
- `ag.json` → `.agentflow/ag.json`：Agentflow 設定從 v8 遷移到 schema 13。
- `AGENTS.md`：補上工作流程啟動與共用規則指引。

## 問題與決定

- 直接 `git revert` 兩個 TEA 程式碼提交比手改安全，但會連 `.agentflow/` 紀錄與 `docs/explain/*.html` 一起還原。決定把這些路徑復原到 HEAD，只讓程式碼回滾。
- `backend/transcribe_server.py` 的通用 qwen3 推理程式保留不刪。已無可選模型是 `modelType == "qwen3"`，該路徑從 App 無法觸發；刪除會超出要求並移除仍有測試的能力。審查同意。
- 舊的 `selectedModelID` 若指向被移除的模型，設定清單會顯示沒有任何選項被選中。加了一次性修復改回 `macos-speech`。
- Agentflow v8 的 `away-gates: on` 在新版沒有對應項，由擁有者決定 `gate-design` 與 `gate-tracker` 都設 off。`auto-push` 明確寫成 `off` 以符合既有規則。

## 未結項目

- 擁有者需在設定視窗確認模型清單只剩五項。
- 強制終止 App 後是否殘留下載程序或其他快取，本次未驗證。
- A-008 的 LINE 貼上修正仍待實機確認，與本次無關但尚未關閉。
