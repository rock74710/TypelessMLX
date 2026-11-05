# Tracker

## Identity

- **Work key:** A-003-tea-asr-models.

- **Active Ask:** A-003.

- **Goal:** 把 TEA-ASR-1.1 與 TEA-ASR-1.1-mini 加成可選模型，預設仍為 Breeze-ASR-25，並實測速度與品質.

- **Last update:** 2026-11-05 18:20:00 +0800.

- **Evidence commit:** c127ef0ca30a01cae2fa3ac19212c08490a7c264.

## Overall state

- **State:** complete.

- **Reason:** 六項任務都有證據。

- **Total:** 6.

- **Completed:** 6.

- **Remaining:** 0.

## Accepted task checklist

- [x] **T-1:** 確認 mlx_audio 能載入 TEA-ASR 原廠權重。範圍只有探測腳本 scripts/probe-tea-asr.py，不改產品來源。證明：實際載入並轉錄兩段音檔。Proof: scripts/probe-tea-asr.py 實際載入並轉錄兩段音檔，mini 成功；需移除 tokenizer_config.json 的 fix_mistral_regex，否則 transformers 5.3.0 擲出 TypeError。Source: A-003.

- [x] **T-2:** 取得 Breeze 與 TEA mini 在同樣音檔上的基準時間。範圍只有探測腳本。證明：同機連續執行。Proof: 同機連續執行，7.5 秒音檔 Breeze 熱機 0.90 秒、TEA mini 熱機 0.20 秒；記憶體峰值 2.33 對 2.23 GiB；輸出私用區字元確實出現，必須過濾。Source: A-003.

- [x] **T-3:** 在 backend/model_manifest.json 加入 tea-asr-11 與 tea-asr-11-mini 兩筆釘住版本與檔案雜湊的來源。範圍只有該檔。Proof: 兩個模型都走過 transcribe_server.py --prepare-model，檔案雜湊核對與實際 MLX 載入皆通過。Source: A-003.

- [x] **T-4:** 在 backend/transcribe_server.py 讓 qwen3 路徑支援任何 qwen3 manifest 模型，過濾私用區字元，按模型取用辨識選項，並加上 fix_mistral_regex 相容處理。範圍只有該檔與其測試。Proof: 新增 12 個測試先紅後綠，25 個 Python 測試全部通過；實機轉錄私用區字元數為零。Source: A-003.

- [x] **T-5:** 在 TypelessMLX/Sources/AppState.swift 加入兩個可選模型項目，預設值不變。範圍只有該檔。Proof: release build 通過，八組 Swift 測試通過。Source: A-003.

- [x] **T-6:** 做一次正式實測並記錄結果。範圍只有紀錄檔。Proof: 三個模型同機連續量測，結果寫入 docs/explain/2026-11-05-tea-asr-11-integration.html；因無使用者語料，改用兩段合成語音並已明確標註此限制。Source: A-003.

## Accepted scope changes

- 模型來源改用原作者 BF16 權重，不自行量化。原因：mini 沒有任何第三方 MLX 版本，而完整版唯一的第三方 MLX 版本缺 preprocessor_config.json 無法載入；直接用原廠權重同時滿足來源可信與較小改動，量化留作後續提案。Source: A-003. Effect: 不新增量化流程，模型目錄改為原廠 BF16 權重，待使用者確認。

## Current recovery

- **Current item:** none.

- **Last proven result:** 7.5 秒音檔熱機 Breeze 0.90 秒、TEA mini 0.20 秒、TEA 完整版 0.47 秒；release build 與全部測試通過。

- **Active blocker or running process:** None.

- **Next safe action:** none.

- **Expected changed files:** backend/model_manifest.json, backend/transcribe_server.py, backend/test_*.py, TypelessMLX/Sources/AppState.swift, scripts/probe-tea-asr.py.

## Completion proof

- **All accepted tasks checked:** yes.

- **Blocking accepted decision:** none.

- **Operation running:** no.

- **Next action remaining:** none.

- **Evidence status:** complete.

- **Judgment:** complete.

## Update meaning

- Saving this tracker is a recovery checkpoint, not a stop signal.

- For completed work, Evidence commit names the Git evidence commit, or is not applicable in a plain folder. Local file and test proof is still required.

- Work continues with the next unfinished item unless an independent stop condition applies.
