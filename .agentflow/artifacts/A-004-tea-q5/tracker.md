# Tracker

## Identity

- **Work key:** A-004-tea-q5.

- **Active Ask:** A-004.

- **Goal:** 保留預設模型，比較 TEA BF16 與 Q5；沿用目前分支並保留既有修改.

- **Last update:** 2026-11-05 20:54:00 +0800.

- **Evidence commit:** caa755ff077bf761ceb84ef608a871eda90c7341.

## Overall state

- **State:** complete.

- **Reason:** 實測、HTML 與獨立審查全部完成.

- **Total:** 3.

- **Completed:** 3.

- **Remaining:** 0.

## Accepted task checklist

- [x] **T-1:** 核對兩個原廠快取的釘住版本與雜湊，使用本機 mlx_audio 轉換為 5-bit affine、group size 64。只寫新測試目錄，不更改原廠快取或產品。證明：來源核對與轉換記錄；失敗保留證據，不改用其他位元數冒充 Q5。Proof: results.json conversions 記錄來源檔案雜湊、5-bit 設定、scales 與 uint32 權重數；兩模型實際載入成功。Source: A-003 ans「先用BF16 再測試Q5量化」; A-004.

- [x] **T-2:** 同機同兩段音檔比較兩模型的 BF16/Q5。每個模型獨立程序，記錄載入、暖機、重複轉錄時間、MLX 記憶體峰值、檔案大小與文字。範圍 scripts/benchmark-tea-q5.py 與本輪 results.json；無真人語料時明示限制。Proof: results.json benchmarks 保存四組各兩段、各五次暖機轉錄，HTML 明示合成語音限制。Source: A-004.

- [x] **T-3:** 寫 docs/explain/2026-11-05-tea-q5-comparison.html，核對證據與必要獨立審查，交付紀錄。只提交本輪檔案，不改預設模型或 App 清單。Proof: HTML 已保存讀回；cross-check.md 三項 PASS；主代理核對差異與範圍，既有修改未納入。Source: A-003 ans「先不用」; A-004 分支回答.

## Accepted scope changes

- None.

## Current recovery

- **Current item:** none.

- **Last proven result:** 四組實際轉錄通過；results.json 保存五次測量與輸出；mini Q5 出現 mlx 拆字.

- **Active blocker or running process:** None.

- **Next safe action:** none.

- **Expected changed files:** scripts/benchmark-tea-q5.py, .agentflow/artifacts/A-004-tea-q5/tracker.md, .agentflow/artifacts/A-004-tea-q5/results.json, .agentflow/artifacts/A-004-tea-q5/cross-check.md, docs/explain/2026-11-05-tea-q5-comparison.html, .agentflow/devlog.md.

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
