# Tracker

## Identity

- **Work key:** A-005-tea-options.

- **Active Ask:** A-005.

- **Goal:** 交付日常配置建議，明確標示 mini BF16，新增完整版 Q5 可選模型，保留預設與既有選項.

- **Last update:** 2026-11-05 22:44:07 +0800.

- **Evidence commit:** ce5b0b054080f6338a309ad44850b59da1b24438.

## Overall state

- **State:** complete.

- **Reason:** 兩選項接入、實機後端驗證、套件與獨立 QC 完成；根紀錄提交仍待既有 hook 問題回答.

- **Total:** 4.

- **Completed:** 4.

- **Remaining:** 0.

## Accepted task checklist

- [x] **T-1:** 回答「實測上你跟Breeze跟這四組你會怎建議日常使用配置」。範圍 docs/explain/2026-11-05-daily-asr-configuration.html。Proof: 文件已保存讀回並提交 4bd65aa；建議 mini BF16 主用，完整版 BF16 交叉比對，Breeze 備援；品質與批次限制明示。Source: A-005 第一項.

- [x] **T-2:** 回應「這邊就多增加mini BF16 與完整版的Q5做為選擇」。只修改 AppState 的模型項目、backend manifest/驗證/準備/路由、ModelReadiness 的 local_models 支援、SettingsView 的本機模型準備與狀態及對應測試。mini 保持原 ID 並明示 BF16；Q5 新 ID，保留所有既有選項與預設。固定來源、固定輸出雜湊，另存正式模型目錄，重用既有準備與 readiness 機制。失敗不發布 ready。證明：缺少新功能的測試先紅後綠、release build 與受影響測試。Proof: verification.md、model-verification.json；release、八組 Swift、31 個 Python、正式 Q5 準備與轉錄、真實 Swift/Python marker 全數通過。Source: A-005 第二項.

- [x] **T-3:** 主代理驗證 Q5 真實準備、狀態與正式轉錄路徑，確認 Chinese 選項、私用區清理與未準備拒絕。僅使用已核對來源與既有合成語音。證明：實際命令退出碼與輸出；失敗保留錯誤並修正本輪範圍。Proof: verification.md、model-verification.json；release、八組 Swift、31 個 Python、正式 Q5 準備與轉錄、真實 Swift/Python marker 全數通過。Source: A-005 第二項.

- [x] **T-4:** 保存 HTML 接入結果、獨立審查與本輪紀錄。只提交本輪來源與記錄；不改既有 Overlay/.gitignore/其他文件。根 devlog hook 略過仍待先前回答，不視新請求為略過授權。證明：主代理 diff 檢查與 QC 三項判定。Proof: cross-check.md 的 Outcome/Minimality/Conformance 均 PASS，主代理已讀原始報告並核對來源；HTML、實作與驗證已交付，根 devlog 先留本機。Source: A-005.

## Accepted scope changes

- None.

## Current recovery

- **Current item:** none.

- **Last proven result:** 兩模型正式 marker 通過，Q5 實際準備與轉錄通過，release/八組 Swift/31 個 Python/簽章套件與獨立 QC 均通過.

- **Active blocker or running process:** None.

- **Next safe action:** none.

- **Expected changed files:** TypelessMLX/Sources/AppState.swift, TypelessMLX/Sources/ModelReadiness.swift, TypelessMLX/Sources/SettingsView.swift, TypelessMLX/Tests/ModelReadiness/main.swift, backend/model_manifest.json, backend/transcribe_server.py, backend/model_validation.py（如必要）, backend/test_tea_q5_support.py, backend/test_tea_asr_support.py（如必要）, docs/explain/2026-11-05-daily-asr-configuration.html, .agentflow/artifacts/A-005-tea-options/, .agentflow/devlog.md.

## Completion proof

- **All accepted tasks checked:** yes.

- **Blocking accepted decision:** none.

- **Operation running:** no.

- **Next action remaining:** none.

- **Evidence status:** complete.

- **Judgment:** complete.

## Update meaning

- Saving this tracker is a recovery checkpoint, not a stop signal.

- Work continues with the next unfinished item unless an independent stop condition applies.
