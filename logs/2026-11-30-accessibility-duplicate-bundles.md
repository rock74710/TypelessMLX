# 2026-11-30 輔助使用權限加不進去

## 做了什麼

查出 macOS 輔助使用權限無法加入的主因：系統中有 14 個 App 複本共用 Bundle ID `com.typelessmlx.app`。
清除多餘複本、退出掛載中的 DMG、重建系統登錄資料、重設輔助使用紀錄，並重新啟動 App。

## 檔案變動

新增 `docs/explain/2026-11-30-accessibility-duplicate-bundles.html`（原因與處理步驟）。
更新 `.agentflow/devlog.md`（A-025 回合、RUN-001、STATUS）。
未改動任何原始碼。

## 問題與決定

簽章、指定需求、Info.plist、沙盒設定均正常，排除為原因。
複本採移動而非刪除，放到 `~/.local/share/typelessmlx/app-backups/dedup-20261130-201004/`，並加 `.metadata_never_index` 停止索引，保留還原空間。

## 待辦

等擁有者確認輔助使用開關是否留住，再從日誌驗證 `ax=true`（Q-025-1）。
評估修改 `build-app.sh`，避免 `build/` 再累積相同 Bundle ID 的複本（Q-025-2）。
