# 2026-12-19 Apple 公證準備

## 做了什麼

依 Q-052-1 的授權，為 1.4.0 準備 Apple 公證。`build-app.sh` 新增 `--notarize`：要求 Developer ID Application 身分，加上強化執行階段與安全時間戳記，改成內層先簽、套件後簽（移除 `--deep`），再送交 App 與 DMG 公證、蓋票證、重算 SHA-256，最後以 `spctl` 驗收。Q-053-1 與 Q-053-2 依建議維持現狀，不需改動程式。

## 改了哪些檔案

`build-app.sh`（公證流程與簽章旗標）、`README.md`（發布建置與認證建立說明）、`.agentflow/devlog.md`（A-054 紀錄）。

## 問題與決定

發現已發布的 1.4.0 DMG 實際是 Apple Development 簽章，沒有強化執行階段，與紀錄中「Developer ID 簽章」的說法不符。Apple Development 無法通過公證，所以 1.4.0 必須用 Developer ID 重新建置並重新上傳資產。外部審查指出兩項缺陷並已修正：DMG 送件前未自行簽章、以 SHA-1 指紋提供的 `SIGN_IDENTITY` 被誤判為非 Developer ID。驗證建置覆寫了本機 `build/TypelessCoreAI-1.4.0.dmg`，與旁邊的 `.sha256` 不再相符；GitHub 上的資產未受影響。

## 待辦

擁有者建立 notarytool 認證（Apple ID 與 app-specific password）後才能實際送件。公證後的 Gatekeeper 放行、強化執行階段下的麥克風與輔助使用行為尚未實機驗證。`release-notes/TypelessCoreAI-1.4.0.md` 的簽章說明待 Q-054-2 決定是否更正。

## 2026-12-19 後續：改以 Developer ID 重新發布

擁有者決定不申請公證，改用 Developer ID 重新簽署並換掉 GitHub v1.4.0 的資產。DMG 與 `.sha256` 已覆蓋上傳，發行說明末段改寫簽章說明並新增「2026-12-19 資產更新」一節。以重新下載的資產核對：SHA-256 相符，DMG 與其中的 App 皆為 Developer ID 簽章含強化執行階段。公開 repo 的 `build-app.sh` 與 `release-notes` 變更尚未推送，待 Q-057-1 決定。

## 2026-12-19 更正與公開 repo 同步

更正一項錯誤判斷：先前說已發布的 1.4.0 DMG 是 Apple Development 簽章。實際檢查的是本機 `build/` 的 DMG，而它在 A-053 跑 `./build-app.sh` 時已被重新簽成開發憑證並覆寫，旁邊的 `.sha256` 仍是發布時的值，兩者不符被誤判成發布資產有問題。依 2026-12-18 的發布紀錄，上傳的資產本來就是 Developer ID。GitHub 發行說明與 `release-notes/TypelessCoreAI-1.4.0.md` 中相關敘述已改為實際差異：強化執行階段、DMG 簽章與新的 SHA-256。

`build-app.sh` 與 `README.md` 已推上公開 repo main（`d53b3e2..36403e4`，快轉，未 force push）。依既有做法公開 repo 不收 `CHANGELOG.md` 與 `release-notes/`。

教訓：`build/` 的產物會被後續建置覆寫，`.sha256` 不會跟著更新。要查驗已發布的資產，應該從 release 下載，不要信任本機同名檔案。
