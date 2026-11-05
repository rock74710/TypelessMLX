# Tracker

## Identity

- **Work key:** A-005-tea-options.

- **Active Ask:** A-005.

- **Goal:** 交付日常配置建議，明確標示 mini BF16，新增完整版 Q5 可選模型，保留預設與既有選項.

- **Last update:** 2026-11-05 22:29:48 +0800.

- **Evidence commit:** uncommitted.

## Overall state

- **State:** active.

- **Reason:** Q5 接入與驗證未完成.

- **Total:** 4.

- **Completed:** 3.

- **Remaining:** 1.

## Accepted task checklist

- [x] **T-1:** 回答「實測上你跟Breeze跟這四組你會怎建議日常使用配置」。範圍 docs/explain/2026-11-05-daily-asr-configuration.html。Proof: 文件已保存讀回並提交 4bd65aa；建議 mini BF16 主用，完整版 BF16 交叉比對，Breeze 備援；品質與批次限制明示。Source: A-005 第一項.

- [x] **T-2:** 回應「這邊就多增加mini BF16 與完整版的Q5做為選擇」。只修改 AppState 的模型項目、backend manifest/驗證/準備/路由、ModelReadiness 的 local_models 支援、SettingsView 的本機模型準備與狀態及對應測試。mini 保持原 ID 並明示 BF16；Q5 新 ID，保留所有既有選項與預設。固定來源、固定輸出雜湊，另存正式模型目錄，重用既有準備與 readiness 機制。失敗不發布 ready。證明：缺少新功能的測試先紅後綠、release build 與受影響測試。Proof: verification.md、model-verification.json；release、八組 Swift、31 個 Python、正式 Q5 準備與轉錄、真實 Swift/Python marker 全數通過。Source: A-005 第二項.

- [x] **T-3:** 主代理驗證 Q5 真實準備、狀態與正式轉錄路徑，確認 Chinese 選項、私用區清理與未準備拒絕。僅使用已核對來源與既有合成語音。證明：實際命令退出碼與輸出；失敗保留錯誤並修正本輪範圍。Proof: verification.md、model-verification.json；release、八組 Swift、31 個 Python、正式 Q5 準備與轉錄、真實 Swift/Python marker 全數通過。Source: A-005 第二項.

- [ ] **T-4:** 保存 HTML 接入結果、獨立審查與本輪紀錄。只提交本輪來源與記錄；不改既有 Overlay/.gitignore/其他文件。根 devlog hook 略過仍待先前回答，不視新請求為略過授權。證明：主代理 diff 檢查與 QC 三項判定。Source: A-005.

## Accepted scope changes

- None.

## Current recovery

- **Current item:** T-4.

- **Last proven result:** 日常配置說明已提交；mini BF16 已有來源與清單項目；Q5 目前只有實驗檔案.

- **Active blocker or running process:** None.

- **Next safe action:** 獨立 QC 與交付記錄.

- **Expected changed files:** TypelessMLX/Sources/AppState.swift, TypelessMLX/Sources/ModelReadiness.swift, TypelessMLX/Sources/SettingsView.swift, TypelessMLX/Tests/ModelReadiness/main.swift, backend/model_manifest.json, backend/transcribe_server.py, backend/model_validation.py（如必要）, backend/test_tea_q5_support.py, backend/test_tea_asr_support.py（如必要）, docs/explain/2026-11-05-daily-asr-configuration.html, .agentflow/artifacts/A-005-tea-options/, .agentflow/devlog.md.

## Completion proof

- **All accepted tasks checked:** no.

- **Blocking accepted decision:** none.

- **Operation running:** no.

- **Next action remaining:** T-4.

- **Evidence status:** current.

- **Judgment:** active.

## Update meaning

- Saving this tracker is a recovery checkpoint, not a stop signal.

- Work continues with the next unfinished item unless an independent stop condition applies.
