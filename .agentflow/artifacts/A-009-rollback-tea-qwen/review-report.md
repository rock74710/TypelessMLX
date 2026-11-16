結論：**可接受此回滾，未發現阻擋交付的功能缺陷。風險為 low。** 四個模型已退出正常使用路徑，但仍有文件與無效程式碼可清理。

- **輕微文件遺漏**：[README.md:231](/Users/schsu/Documents/Projects/speech/typelessmlx/README.md:231) 仍寫「Qwen3-ASR 支援」。這可能讓使用者誤認為仍可選用。可保留 mlx-audio 致謝，刪除支援描述。
- **非阻擋維護問題**：[transcribe_server.py:506](/Users/schsu/Documents/Projects/speech/typelessmlx/backend/transcribe_server.py:506) 仍硬編碼 `qwen3-asr-0.6b`。實測該分支必定回傳 `ModelValidationError`。目前 App 無法選到此分支，因此不是正常聽寫缺陷。
- 「保留已測試能力」的理由不完整。現有 Qwen 測試直接呼叫推論函式，未涵蓋已失效的 readiness 入口。較小的替代方案是明確拒絕 `qwen3`，移除不存在的模型查詢。

已確認的結果：

- 指定 `code.diff` 與目前工作樹的任務檔案完全一致。
- 四個模型均已從 `availableModels` 與 manifest 移除。
- 四個模型的 `check_model_status()` 與 `prepare_model()` 均拒絕請求，不會開始下載。
- 舊 `selectedModelID` 會在初始化時改為 `macos-speech`。此修正合理，且保留有效選擇。
- 舊 readiness marker 無法通過目前 Swift manifest 檢查，不能重新啟用已移除模型。
- `ModelReadiness.swift`、`SettingsView.swift`、`model_validation.py`、`transcribe_server.py` 與 `c127ef0^` 完全一致。
- 未發現上述回滾遺失後續無關修改。
- `e1ee390` 修改的三個貼上相關檔案與 HEAD 一致，LINE 修正仍在。
- `~/.local/share/typelessmlx/experiments/A-004-q5` 已不存在。

限制與風險：

- **風險：low。** 主要影響是舊 Qwen 呼叫收到錯誤，以及文件造成誤解。未發現保留模型受損。
- 下載途中更新尚未實測。安裝腳本會終止 App；正常終止流程會呼叫 `cancelDownload()`。
- 強制終止後是否留下下載程序或其他快取，本次未驗證。不能宣稱所有模型權重皆已清除。
- 主持端提供的編譯、測試及安裝結果未重跑。本次僅做唯讀比對與不寫檔的 Python 檢查。
- 沒有 system-invariant registry，也沒有本輪 design／tracker；無 INV／AC ID 可核對。
- 歷史 CHANGELOG 與排除檔案不列為清理缺陷。未寫入 HTML、紀錄或設定。

已檢查的變更路徑：

- `README.md`
- `TypelessMLX/Sources/{AppState,ModelReadiness,SettingsView}.swift`
- `TypelessMLX/Tests/ModelReadiness/main.swift`
- `backend/{model_manifest.json,model_validation.py,test_model_validation.py,transcribe_server.py}`
- 已刪除的 `backend/{test_tea_asr_support,test_tea_q5_support}.py`
- 已刪除的 `scripts/{benchmark-tea-q5,probe-tea-asr}.py`

下一步：修正文末致謝描述。建議將 Qwen readiness 分支改成明確的不支援錯誤。其餘回滾可保留，無需擴大刪除推論引擎。
