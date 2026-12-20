# A-005 驗證紀錄

- Release build、八組 Swift 測試與 31 個 Python 測試通過。主代理執行 `env PATH=<venv>/bin:$PATH ./scripts/test-upgrade.sh`，退出 0。原始本機日誌：/tmp/typelessmlx-A005-tests.log。

- `transcribe_server.py --prepare-model tea-asr-11-q5` 退出 0。實際從 pinned BF16 轉換；固定輸出雜湊、設定、strict loader 與正式目錄 marker 全部通過。原始日誌：/tmp/typelessmlx-A005-prepare.log。

- 正式 `transcribe(..., model_type="qwen3")` 回傳「我昨天用 mlx 跑語音辨識，速度比預期快很多。」。來源為既有 /tmp/tea-probe/a2.wav，SHA-256 已於 A-004 結果保存。Chinese 選項與私用區清理檢查通過；結果存 model-verification.json。

- 主代理將實際 ModelReadiness.swift 與最小 bridge stub 編譯，呼叫真正 Python --check-model，再讀兩個模型的真實 marker。mini BF16 與完整版 Q5 均 PASS。測試用程式位於 /tmp/typelessmlx-A005-readiness/main.swift。

- 真實 PTY 執行 --check-model tea-asr-11-q5，輸出 ready 並退出 0。

- ./build-app.sh 退出 0；App 與 TypelessMLX-1.0.3.dmg 已建立，codesign --verify --deep --strict 通過。尚未安裝或啟動。原始日誌：/tmp/typelessmlx-A005-package.log。

- 既有 AudioRecorder.swift:315 的 CFString 指標警告仍存在，與本輪無關。

- 主代理讀過全部本輪差異，保留預設與既有 ID；已將來源下載部分改為重用 _prepare_remote_model，避免重複來源修復邏輯。未修改原廠快取或既有 Overlay、.gitignore 等來源。

- 限制：只有合成語音；沒有本次 App 的麥克風、快捷鍵與貼上驗收。套件包含工作目錄中使用者既有 Overlay 修改，本輪沒有改動該檔。
