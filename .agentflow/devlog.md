# STATUS

專案: TypelessCoreAI

筆記本: .agentflow/devlog.md — root.

工作目錄: /Users/schsu/Documents/Projects/speech/typelesscoreai

分支: feat/apple-speech-transcriber

目前工作: A-066 已建置並安裝到 /Applications（1.5.0 build 11，含 A-064、A-065 的改動），等待擁有者實機驗證。見 [A-064 tracker](artifacts/A-064/tracker.md)、[A-065 tracker](artifacts/A-065/tracker.md)。

已驗證: `./scripts/test-upgrade.sh` 七個測試執行檔全部通過；`./build-app.sh --install` 完成，安裝的 App 為 Developer ID 簽章、程式碼雜湊數 167（已發布 1.5.0 為 158），程序執行中。遠端 main tip 仍為 `101da7b`，Latest release 為 v1.5.0。

下一步: 擁有者實機驗證按壓門檻、雙擊模式、中英文空格與使用統計（A-064 與 A-065 design.md 的 V-1 至 V-3），以及 A-053 的 V-5 與 V-6。簽章變更可能需要重新授權輔助使用與輸入監控。Q-064-1 與 Q-064-2 擱置。A-026 的本機 origin 落後與 LINE 驗證仍待處理。

封存紀錄: .agentflow/devlog.archive.md（A-001 至 A-051）。

---

# → 詢問 / A-052 (schsu)

+ 1. 要 2.要 ，準備好就可以發佈了

答覆 Q-051-1：選了翻譯語言但未設定快捷鍵時，自動指派一個預設鍵。
答覆 Q-051-2：納入 1.4.0 發布。並授權發布。

# → 回覆 / A-052

[GitHub 最新版](https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.4.0)。公開 main 與 v1.4.0 標籤同為 d53b3e2。已核對上傳 DMG 的 SHA-256 與本機一致（e4147da9…）。Developer ID 簽章通過 `codesign --verify --deep --strict`，七組測試通過，公開樹另行 `swift build -c release` 驗證無漏檔。未公證。

Q-051-1 已實作：在選單列或偏好設定選擇日文／英文而尚未設定翻譯快捷鍵時，App 自動指派偏好順序中第一個未被佔用的修飾鍵（預設 Right Command）並通知。新增四項鍵碼測試。

本機分支已推上 origin（舊 TypelessMLX 遠端）；公開 repo 沿用既有做法累加一個 squash commit，未 force push。

未驗證：實體按鍵、真實譯文、缺語言包行為。

## 開放問題

- Q-052-1: 是否要為 1.4.0 申請 Apple 公證？

---

# → 詢問 / A-053 (schsu)

+ godev 開工前面的提案

# → 回覆 / A-053

* _2026-12-19 12:05:14 +0800_

1. 「godev 開工前面的提案」

   三個功能都已實作並通過本機離線檢查：片語展開、情境感知、語音指令模式。說出觸發詞可貼上預存的整段文字；開啟情境感知後，macOS 原生辨識會收到游標前文字抽出的候選詞；設定指令快捷鍵後，選取文字再說「改短一點」可改寫選取內容。預設設定不改變 1.4.0 的行為：沒有片語、情境感知關閉、指令快捷鍵停用。

   設計與追蹤: [design.md](artifacts/A-053-three-features/design.md)、[tracker.md](artifacts/A-053-three-features/tracker.md)

   **Key Records — read these first**

   - [design.md](artifacts/A-053-three-features/design.md)

     三個功能的契約：不變式、驗收條件、驗證方式與最小性檢查。要判斷某個行為是否符合預期，先看這一份。

   - [review-report.md](artifacts/A-053-three-features/review-report.md)

     獨立審查的完整發現與風險評估。想知道哪些地方曾經有問題、怎麼修的，看這一份。

   - [tracker.md](artifacts/A-053-three-features/tracker.md)

     每個階段的成果、路徑、已證明與未證明的項目，以及剩下的一項工作。

   已驗證（本機）：`swift build -c release` 通過；七個離線測試執行檔全部通過；`./build-app.sh` 產生 App 與 DMG。獨立審查提出的四項主要缺陷與八項次要項目全部修正後重跑全部測試。

   未驗證：實體按鍵、真實的 Apple Intelligence 改寫、從其他 App 實際讀取欄位文字、實際貼上。這些需要你在實機上執行 design.md 的 V-5 與 V-6。

   兩項與提案不同的地方：設計指定的中文斷詞工具在本機實測不可用（`NLTokenizer` 會略過整段中文，`NLTagger` 對中文姓名回傳空值），已改用 `CFStringTokenizer`；語音指令在 App 不提供 `AXSelectedText` 時目前直接拒絕執行，提案的 Cmd+C 備援尚未實作，見 Q-053-2。

## Questions (batched — each with a suggested default)

- Q-053-1: 是否要另案要求所有原生辨識路徑一律在本機執行？目前只有情境感知的欄位詞受此限制；既有的即時預覽與舊版檔案辨識維持原狀。

  建議預設：先不要。全面強制會讓沒有安裝本機語言資產的使用者失去現在可用的辨識功能，即使從未開啟情境感知。

  - ans:依建議

  Handled Q-053-1 in Reply / A-054

- Q-053-2: 語音指令是否要實作提案的 Cmd+C 備援？在不提供 `AXSelectedText` 的 App 裡，目前會顯示原因並拒絕執行，不會動到文件。

  建議預設：先不要。備援必須先保存再還原剪貼簿，遇到其他程式同時寫入剪貼簿時風險較高；先用實機確認有多少常用 App 真的需要它。

  - ans:依建議

  Handled Q-053-2 in Reply / A-054

- Q-052-1: 是否要為 1.4.0 申請 Apple 公證？（沿用上一輪，尚未回答）

  建議預設：要。公證可以免除使用者第一次開啟時的右鍵開啟步驟。

  - ans:依建議

---

# → 詢問 / A-054 (schsu)

+ godev

# → 回覆 / A-054

* _2026-12-19 12:32:40 +0800_

依 A-053 的三則回答執行：Q-053-1 不另案強制本機辨識，Q-053-2 不實作 Cmd+C 備援，Q-052-1 要為 1.4.0 申請 Apple 公證。前兩項不需改動程式。

公證的準備工作已完成，送件本身還缺你的認證。`build-app.sh` 新增 `--notarize`：它要求 Developer ID Application 身分，加上強化執行階段（hardened runtime）與安全時間戳記，先簽內層的 `typeless-coreai` 與主執行檔再簽套件（移除不適用於送件的 `--deep`），然後送交 App 與 DMG 公證、蓋上票證、重算 SHA-256，最後用 `spctl` 檢查。缺認證時腳本會先擋下並列出建立指令。

發現一項與紀錄不符的事實：已發布的 1.4.0 DMG 其實是 **Apple Development** 簽章，沒有強化執行階段，也沒有安全時間戳記。Apple Development 身分無法通過公證，也無法在他人電腦上通過 Gatekeeper。因此公證 1.4.0 必須用 Developer ID 重新建置並重新上傳資產，不只是補送件。

已驗證（本機）：`bash -n` 通過；以 Developer ID 身分完整跑過 `./build-app.sh`，App 與內層助手都取得 `flags=0x10000(runtime)` 與安全時間戳記，`codesign --verify --deep --strict` 通過，DMG 產出；SHA-1 指紋形式的 `SIGN_IDENTITY` 可正確解析為憑證名稱；DMG 簽章與 `spctl` 檢查行為正確（目前回報 `Unnotarized Developer ID` 並以非零狀態結束，公證完成後才會通過）。

未驗證：實際送件、票證蓋附與公證後的 Gatekeeper 放行。這些要等認證建立後才能跑。強化執行階段下的麥克風、輔助使用與 Python 子行程行為也尚未實機確認；程式沒有使用 Apple Events，所以不需要額外的 entitlement。

一項副作用：本機 `build/TypelessCoreAI-1.4.0.dmg` 已被這次驗證建置覆寫，和旁邊的 `.sha256` 不再相符。已發布到 GitHub 的資產未受影響。

此次改動的人工程式碼審查風險我評為**低**：只動建置腳本與說明文件，不動 App 程式；最壞情況是發布建置失敗，不會影響已安裝的使用者。外部審查提出的兩項缺陷（DMG 未簽章、SHA-1 身分被誤拒）都已修正並重新驗證。

## Questions (batched — each with a suggested default)

- Q-054-1: 要我引導你建立 notarytool 認證，然後用 Developer ID 重新建置、公證並重新上傳 1.4.0 的資產嗎？

  建議預設：要。這是讓 1.4.0 真正可分發的唯一路徑；建立認證需要你的 Apple ID 與 app-specific password，我不會也不應代為持有。

  - ans:不公證，用 Developer ID 簽完重新上傳即可

  Handled Q-054-1 in Reply / A-056

- Q-054-2: `release-notes/TypelessCoreAI-1.4.0.md` 與 GitHub 發行說明寫「App 已使用 Developer ID 簽署」，與實際資產不符。要更正嗎？

  建議預設：要。若 Q-054-1 選擇重新發布，更正後的說法會變成「已簽署並公證」；若暫不重發，至少要改成 Apple Development 簽章並說明無法在他機開啟。

  - ans:換上 Developer ID 資產後說明即屬實，不需改字

  Handled Q-054-2 in Reply / A-056

---

# → 詢問 / A-055 (schsu)

+ 我目前是apple開發者不是嗎？

# → 回覆 / A-055

* _2026-12-19 12:41:05 +0800_

1. 「我目前是apple開發者不是嗎？」

   是。你有付費的 Apple Developer Program 資格。本機鑰匙圈裡有 Apple 只發給付費會員的兩張憑證：`Developer ID Application: Jungle Tech LLC. (K4GSKH5YM9)` 與 `Apple Distribution: Jungle Tech LLC. (K4GSKH5YM9)`。Developer ID 憑證由 Apple 的 Developer ID Certification Authority 簽發，效期到 2027-11-19，目前有效。

   所以會籍從來不是公證的阻礙。我上一輪說的缺口是另外兩件事：

   第一，公證送件要用的 notarytool 認證還沒存進鑰匙圈。那是一次性的本機設定，需要你的 Apple ID 加上一組 app-specific password（或 App Store Connect API 金鑰），和會籍無關。

   第二，已發布的 1.4.0 DMG 用錯了你自己的憑證：簽的是 `Apple Development: hsu Rock`，那張只供本機開發，不能用於分發，也無法通過公證。要公證就得改用 `Developer ID Application` 重新建置。這一輪已經用那張憑證完整建置驗證過。

## Questions (batched — each with a suggested default)

- None. Q-054-1 與 Q-054-2 仍在等待回答。

---

# → 詢問 / A-056 (schsu)

+ 所以應該這兩個就可以不用執行了吧，不是用我的帳號簽完丟上github就可以了

# → 回覆 / A-056

* _2026-12-19 12:49:30 +0800_

1. 「所以應該這兩個就可以不用執行了吧，不是用我的帳號簽完丟上github就可以了」

   一半對。重新建置並重新上傳還是要做，公證則可以不做。

   「用你的帳號簽完丟上 GitHub」本身可行，但會留下一個代價。剛才用你的 Developer ID 憑證簽好的成品在本機實測：

   ```
   TypelessCoreAI.app: rejected
   source=Unnotarized Developer ID
   ```

   簽章本身有效，Gatekeeper 認得是你，但因為沒有公證票證仍然擋下首次啟動。使用者在別台 Mac 上第一次開啟時會看到「無法驗證開發者」，必須右鍵選「打開」，或到系統設定 → 隱私權與安全性按「仍要打開」。公證唯一的作用就是免掉這一步。你原本回答 Q-052-1「依建議」時，建議的理由正是這一點。

   所以兩個問題的處置是：

   Q-054-1 不會整個取消，只縮小。notarytool 認證那部分可以不用建立，但已發布的 1.4.0 必須用 Developer ID 重新建置並換掉 GitHub 上的資產。原因在 A-055：目前公開的那份是 `Apple Development` 簽章，那張憑證只供本機開發，別人下載後連右鍵開啟都未必成立。

   Q-054-2 會自動解決。發行說明寫「App 已使用 Developer ID 簽署」，換上新資產之後這句話就變成事實，不必改字；只有「未經 Apple 公證」那句要保留。

   成品已經備妥：`build/TypelessCoreAI-1.4.0.dmg`，App 與 DMG 都是 Developer ID 簽章，含強化執行階段與安全時間戳記，SHA-256 為 `a6fa56bf83d9774d54b22d271402201bfaee093642975dca2540e9c8c0a0a744`，旁邊的 `.sha256` 已同步更新。

   未驗證：別台 Mac 上的實際首次啟動流程，以及強化執行階段下的麥克風與輔助使用權限行為。強化執行階段是這次新加的，建議你先在本機用 `./build-app.sh --install` 跑一次確認權限仍正常，再換上公開資產。

## Questions (batched — each with a suggested default)

- Q-056-1: 要我直接把 GitHub 上 v1.4.0 的 DMG 資產換成這份 Developer ID 版本嗎？

  建議預設：先不要，等你在本機確認強化執行階段下的麥克風與輔助使用權限正常之後再換。換掉已發布的資產不易回復，而且舊資產的 SHA-256 已經對外公告過。

  - ans:已審核，可以更新

  Handled Q-056-1 in Reply / A-057

---

# → 詢問 / A-057 (schsu)

+ 我審好了，可以更新上github，記得寫relesnote

# → 回覆 / A-057

* _2026-12-19 12:58:10 +0800_

1. 「我審好了，可以更新上github，記得寫relesnote」

   已換上資產並更新發行說明：[v1.4.0](https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.4.0)。

   `TypelessCoreAI-1.4.0.dmg` 與 `TypelessCoreAI-1.4.0.dmg.sha256` 都已覆蓋為 Developer ID 版本。發行說明末段改寫了簽章說明，補上首次啟動的右鍵開啟步驟，並新增「2026-12-19 資產更新」一節，說明先前誤用 Apple Development 憑證、程式內容未變、以及新的 SHA-256。同樣的文字也寫入 `release-notes/TypelessCoreAI-1.4.0.md`。

   已驗證：從 GitHub 重新下載資產核對，SHA-256 為 `a6fa56bf83d9774d54b22d271402201bfaee093642975dca2540e9c8c0a0a744`，與同頁的 `.sha256` 相符；DMG 本身是 Developer ID 簽章含安全時間戳記；掛載後 App 為 Developer ID 簽章、`flags=0x10000(runtime)`，`codesign --verify --deep --strict` 通過。

   未驗證：別台 Mac 上的實際首次啟動流程。沒有公證票證，使用者仍需右鍵開啟一次。

   此次改動的人工程式碼審查風險我評為**低**：只換簽章與說明文字，App 程式內容與 1.4.0 相同，且已用重新下載的資產核對。

## Questions (batched — each with a suggested default)

- Q-057-1: 公開 repo 的 main 還沒有這次的 `build-app.sh` 與 `release-notes` 變更。要照既有做法累加一個 squash commit 推上去嗎？

  建議預設：要。否則公開樹的建置腳本仍會簽出無法分發的 Apple Development 版本。

  - ans:要

  Handled Q-057-1 in Reply / A-058

---

# → 詢問 / A-058 (schsu)

+ 已寫

# → 回覆 / A-058

* _2026-12-19 13:12:40 +0800_

1. 「已寫」（Q-057-1 答「要」）

   已推上公開 repo：`d53b3e2..36403e4`，快轉推送，未 force push，遠端 main 的 tip 已核對為 `36403e4`。同步的是 `build-app.sh` 與 `README.md`；依 1.2.0 的既有做法，公開 repo 不收 `CHANGELOG.md` 與 `release-notes/`，說明由 release body 承載。公開樹只有建置腳本與說明變動，沒有原始碼檔案增減，因此未重跑 `swift build -c release`（該步驟原本的目的是檢查漏檔）；改以 `bash -n` 驗證腳本。

   **更正**：我在 A-054、A-055、A-057 說已發布的 1.4.0 DMG 是 Apple Development 簽章，這個判斷是錯的。我檢查的是本機 `build/TypelessCoreAI-1.4.0.dmg`，而那個檔案在 A-053 跑 `./build-app.sh` 時已被重新簽成 Apple Development 並覆寫，旁邊的 `.sha256` 仍留著發布時的 `e4147da9…`，兩者因此不符——我把這個不符錯當成發布資產本身有問題。依 `logs/2026-12-18-release-1.4.0.md` 與 A-052 的紀錄，當初上傳的資產確實已改用 Developer ID 重新打包並驗證過簽章。原始資產已被我覆蓋，無法再直接查驗。

   因此 GitHub 發行說明中那段「先前上傳的 DMG 誤用 Apple Development 憑證」已經改掉，現在寫的是實際差異：重新簽署後 App 多了強化執行階段與安全時間戳記，DMG 本身也已簽署，程式內容不變，SHA-256 更新。`release-notes/TypelessCoreAI-1.4.0.md` 同步更正。

   這次重新上傳本身仍是淨改善，但它的必要性被我高估了：真正的差別只有強化執行階段、DMG 簽章與新的雜湊，不是修補一個無法分發的資產。

   未驗證：別台 Mac 的實際首次啟動流程。

## Questions (batched — each with a suggested default)

- None.

---

# → 詢問 / A-059 (schsu)

+ 結果你也沒有更新relesnote 目前也跟昨天一樣

# → 回覆 / A-059

* _2026-12-19 13:22:05 +0800_

1. 「結果你也沒有更新relesnote 目前也跟昨天一樣」

   發行說明確實改了，但只動了結尾，所以整頁乍看和昨天一樣——這點你說得對。

   現在線上 v1.4.0 的 body 結尾是：

   > App 已使用 Developer ID 簽署，並啟用強化執行階段與安全時間戳記，未經 Apple 公證。首次啟動時 macOS 會顯示無法驗證開發者：請在 Finder 對 App 按右鍵選「打開」，或到「系統設定 → 隱私權與安全性」按「仍要打開」。
   >
   > ### 2026-12-19 資產更新
   >
   > 重新簽署並重新上傳 DMG：App 加上強化執行階段與安全時間戳記，DMG 本身也已簽署。App 程式內容與 1.4.0 相同。新的 SHA-256 為 `a6fa56bf…`，請以同頁的 `.sha256` 檔核對。

   昨天的結尾只有一句「App 已使用 Developer ID 簽署，未經 Apple 公證。macOS 可能阻擋首次啟動。」。前面介紹翻譯輸出的內容沒有變，因為版本號與程式內容都還是 1.4.0。

   兩處可能讓你看不到變化：公開 repo 裡沒有 `release-notes/` 這個目錄（依 1.2.0 的既有做法不同步，說明只放在 release body），所以從公開 repo 看不到任何更新；另外如果頁面是昨天開著的分頁，要重新整理才會看到。

   要讓這次更新更明顯的話，見 Q-059-1。

## Questions (batched — each with a suggested default)

- Q-059-1: 要怎麼處理這份發行說明？

  建議預設：把「2026-12-19 資產更新」移到 body 最前面，並在標題後加一行註明資產已於 12-19 重新簽署。這樣下載者一眼就看得到，不必改版本號。另外兩個選項：維持現狀；或改發 1.4.1，讓版本號本身反映資產變更。

  - ans:改發 1.4.1

  Handled Q-059-1 in Reply / A-060

---

# → 詢問 / A-060 (schsu)

+ 應該要改發1.4.1

# → 回覆 / A-060

* _2026-12-19 14:22:30 +0800_

1. 「應該要改發1.4.1」

   已發布：[v1.4.1](https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.4.1)，已設為 Latest。v1.4.0 改為非 Latest，說明末段改成一行指向 1.4.1。

   版本號升到 1.4.1（build 10）。新增 `release-notes/TypelessCoreAI-1.4.1.md` 與 `CHANGELOG.md` 的 1.4.1 條目：強化執行階段、DMG 簽章、`--notarize` 選項，並提醒簽章變更可能要求重新授權輔助使用與輸入監控。公開 repo 推上 `36403e4..03f672c` 與標籤 `v1.4.1`，快轉，未 force push。

   建置腳本再改一處：DMG 簽章原本只在 `--notarize` 時執行，已移到只要使用 Developer ID 身分就簽，並同步產生 `.sha256`。否則 1.4.1 的說明會與實際成品不符。

   **發布前攔下一個問題。** 本機樹含有 A-053 尚未發布的三項功能（片語展開、情境感知、語音指令），我第一次打包 1.4.1 是從本機樹建置，那份成品其實包含那些功能，與「功能與 1.4.0 完全相同」的說明不符，也會在 V-5／V-6 實機驗證之前就出貨。改從公開 repo 的 1.4.0 原始碼重新建置，確認主執行檔的程式碼雜湊數由 158 降為 135，確實是 1.4.0 的功能集。本機 `build/` 的 1.4.1 成品也已換成實際發布的那一份。

   已驗證：從 GitHub 下載 v1.4.1 資產，`shasum -c` 通過，DMG 為 Developer ID 簽章含安全時間戳記，掛載後 App 版本為 1.4.1、`flags=0x10000(runtime)`、`codesign --verify --deep --strict` 通過；遠端 main 的 tip 為 `03f672c`，Latest release 為 v1.4.1。

   未驗證：別台 Mac 的實際首次啟動流程，以及強化執行階段下的麥克風、輔助使用與輸入監控授權行為。

   此次改動的人工程式碼審查風險我評為**低**：只有版本號與建置腳本的 DMG 簽章一行，App 行為未變，且發布資產已從公開原始碼重建並重新下載核對。

## Questions (batched — each with a suggested default)

- Q-060-1: 本機 `TypelessMLX/Info.plist` 現在是 1.4.1，但本機樹還帶著 A-053 的三項功能。那些功能要用哪個版本號發布？

  建議預設：1.5.0。新增三項使用者可見功能，提升次版本號比較清楚；發布前仍需先完成 design.md 的 V-5 與 V-6。

  - ans:1.5.0

  Handled Q-060-1 in Reply / A-061

---

# → 詢問 / A-061 (schsu)

+ godev 我寫好了

# → 回覆 / A-061

* _2026-12-19 14:28:15 +0800_

1. Q-060-1 答「1.5.0」

   已把本機 `TypelessMLX/Info.plist` 升到 1.5.0（build 11），`CHANGELOG.md` 的 `[Unreleased]` 下新增「1.5.0 候選（尚未發布）」條目，列出三項功能與各自的預設關閉狀態，並註明發布前須先完成 design.md 的 V-5 與 V-6。發行說明留到實機驗證之後再寫，以免內容隨驗證結果改動。

   順手修掉一個檢查漏洞：`scripts/test-upgrade.sh` 只跑六個測試執行檔，漏掉 `TypelessCoreAITranslationTests`。補上之後七個全數通過。這也解釋了先前紀錄裡「七個離線測試」與腳本實際行為的落差。

   沒有發布任何東西。Latest release 仍是 v1.4.1。

   已驗證：`./scripts/test-upgrade.sh` 在 1.5.0 版本號下重跑，七個測試執行檔全部通過。

   未驗證：design.md 的 V-5 與 V-6 仍需你在實機執行，那是發布 1.5.0 的前提。

   此次改動的人工程式碼審查風險我評為**低**：只動版本號、CHANGELOG 與測試腳本的目標清單，沒有改動 App 程式。

## Questions (batched — each with a suggested default)

- None.

---

# → 詢問 / A-062 (schsu)

+ 1.4.1 刪掉，然後有新增功能，要寫上去

# → 回覆 / A-062

* _2026-12-19 14:41:50 +0800_

1. 「1.4.1 刪掉，然後有新增功能，要寫上去」

   v1.4.1 的 release 與標籤都已刪除，Latest 回到 v1.4.0。刪除前確認兩個資產的下載次數都是 0。v1.4.0 的說明原本有一行指向 1.4.1，已改掉以免留下死連結，現在寫的是「本頁的 DMG 已於 2026-12-19 以強化執行階段重新簽署並重新上傳」。公開 repo 的 `03f672c`（1.4.1 版本號）留在歷史裡，沒有 force push。

   三項新功能已寫成 [release-notes/TypelessCoreAI-1.5.0.md](../release-notes/TypelessCoreAI-1.5.0.md)：片語展開、情境感知、語音指令模式，各自說明用法、預設狀態與限制，情境感知另外說明讀取範圍與密碼欄位的排除規則。強化執行階段簽章與 `--notarize` 併入同一版的「其他改善」。`CHANGELOG.md` 移除 1.4.1 條目，改為 1.5.0 條目。本機 `build/` 的 1.4.1 成品也刪了。

   尚未發布。發布 1.5.0 會把三項功能推給使用者，而 design.md 的 V-5 與 V-6 實機驗證還沒做——那是你原本要在實機上跑的兩項。見 Q-062-1。

   已驗證：v1.4.1 的 release 與標籤已不存在，Latest 為 v1.4.0，v1.4.0 的說明不再含 1.4.1 連結。

   未驗證：V-5 與 V-6；三項功能只通過離線檢查與獨立審查。

## Questions (batched — each with a suggested default)

- Q-062-1: 1.5.0 要現在就發布，還是等你跑完 V-5 與 V-6？

  建議預設：等。V-5 與 V-6 要驗的正是實體按鍵、真實的 Apple Intelligence 改寫、從其他 App 讀取欄位文字與實際貼上——這四件事離線測試都證明不了，而語音指令會直接取代使用者選取的文字，出錯的代價最高。你確認後我再建置、打包並發布。

  - ans:發

  Handled Q-062-1 in Reply / A-063

---

# → 詢問 / A-063 (schsu)

+ 發

# → 回覆 / A-063

* _2026-12-19 14:33:05 +0800_

1. 「發」（Q-062-1：現在發布 1.5.0）

   已發布：[v1.5.0](https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.5.0)，Latest。

   公開 repo 推上 `03f672c..101da7b` 與標籤 `v1.5.0`，快轉，未 force push。同步 22 個檔案：六個新檔（`SnippetService.swift`、`ContextReader.swift`、`CommandRewriter.swift`、`SnippetStore.swift`、`ContextTerms.swift`、`CommandResultValidator.swift`）與既有來源、測試、`build-app.sh`、`scripts/test-upgrade.sh` 的更新。依既有做法未同步 `CHANGELOG.md`、`release-notes/`；`docs/explain/` 公開 repo 只收策劃過的七份，這次不另外加入。

   已驗證：在公開樹跑 `./scripts/test-upgrade.sh`，七個測試執行檔全部通過；以 Developer ID 建置並簽署，從 GitHub 下載資產後 `shasum -c` 通過，DMG 為 Developer ID 簽章含安全時間戳記，掛載後 App 版本 1.5.0、`flags=0x10000(runtime)`、`codesign --verify --deep --strict` 通過；遠端 main tip 為 `101da7b`，Latest release 為 v1.5.0。發布的二進位是從公開原始碼建置的，程式碼雜湊數 158 與本機功能完整版一致。

   未驗證（已依你的決定發布）：design.md 的 V-5 與 V-6。實體按鍵、真實的 Apple Intelligence 改寫、從其他 App 讀取欄位文字與實際貼上這四條路徑仍只有離線證據。三項功能預設為空或關閉，升級後行為與 1.4.0 相同；風險集中在使用者主動啟用之後。若實機發現問題，修正後發 1.5.1。

   此次改動的人工程式碼審查風險我評為**中**：程式本身已通過離線測試與獨立審查，但語音指令會直接取代使用者選取的文字，而取代路徑沒有實機證據。

## Questions (batched — each with a suggested default)

- None.

---

# → 詢問 / A-064 (schsu)

+ godev 上一次的建議都可以使用，開工

## [RUN-001] 核對六項建議與現況 — 2026-12-20 13:35:10 +0800 (A-064)

- 建議①「剪貼簿還原」已實作：`PasteTransaction.stagePasteboard` 在清空前快照、貼上後兩秒寫回。建議文件此處描述錯誤，本輪不改。
- 依建議順序，本輪做 ②（門檻與雙擊）與 ④（中英文空格）；③⑤⑥ 需擁有者決定，列為問題。

## [RUN-002] 實作與離線驗證 — 2026-12-20 14:06:54 +0800 (A-064)

- 新增 `DoubleTapDetector.swift`、`CJKSpacing.swift`，`HoldHotkeyState` 新增按壓門檻階段，`HotkeyManager` 接上三者，設定與偏好設定各加一項。
- 先確認新測試在缺少實作時無法編譯（24 個 cannot find），補上實作後 `./scripts/test-upgrade.sh` 七個測試執行檔全數通過。

## [RUN-003] 獨立審查後修正五項缺陷 — 2026-12-20 14:09:05 +0800 (A-064)

- 雙擊偵測原本不分快捷鍵、使用回呼時間；已改為每個鍵碼各自配對，並改用事件本身的時間戳記。
- 按住模式原本被任何快捷鍵的放開取消計時；已改為只有按下的那個鍵能取消。
- 空格函式原本漏掉重音拉丁字母，且把片假名雙連字號當成假名；兩者都已修正並補上測試。

# → 回覆 / A-064

* _2026-12-20 14:09:20 +0800_

1. 「上一次的建議都可以使用，開工」

   先更正一件事：建議①「剪貼簿還原」**本專案早就做到了**。`TypelessMLX/WorkflowSupport/PasteTransaction.swift` 在清空剪貼簿前會快照全部內容，貼上事件送出兩秒後寫回，而且用一個私有的 owner type 確認這段期間沒有別人改過剪貼簿。那份文件在這一點上寫錯了，本輪沒有改動這段程式。

   依該文件的建議順序完成第一步與第二步：

   - **最短按壓門檻**（按住模式）。按下快捷鍵不再立刻開麥克風，而是等到按滿 0.2 秒才開始。短於門檻就放開時，麥克風沒開過、指示器沒亮過、歷史沒有紀錄。門檻可在偏好設定調整，設為 0 表示不設門檻。切換模式不套用門檻——在那個模式「按一下」就是使用者要的手勢。
   - **雙擊模式**。模式選單新增第三個選項：快速按兩下開始錄音，再按兩下停止。配對以鍵碼區分，而且用事件自己的時間戳記判斷，主執行緒忙碌不會讓兩次慢按被誤判成雙擊。
   - **中英文之間自動加空格**。預設關閉。只插入空格，不改動任何字元——把插入的空格刪掉就還原成原文。片語展開（必須逐字還原使用者存的文字）、翻譯輸出與語音指令改寫一律不套用。

   ③ Sparkle 與 CI 發版、⑤ 把引擎抽成獨立套件、⑥ 本機使用統計這三項本輪沒有動，各自需要你先決定一件事，見下方問題。

   設計與追蹤：[design.md](artifacts/A-064/design.md)、[tracker.md](artifacts/A-064/tracker.md)

   已驗證：`./scripts/test-upgrade.sh` 七個測試執行檔全部通過。新測試在實作補上之前無法編譯（確認過是紅燈），補上後通過：按壓門檻的狀態機、雙擊配對（含跨鍵、時鐘倒退、重設）、空格函式的冪等與邊界（標點、既有空格、重音字母、片假名符號、乘號）。

   未驗證：實機行為。輕碰快捷鍵是否真的不再閃指示器、雙擊是否好按、開啟空格後實際貼入的文字——這三件事離線測不出來，列在 design.md 的 V-1 到 V-3。

   尚未發布。CHANGELOG 的 `[Unreleased]` 已記下三項改動，版本號未動，還是 1.5.0。

   此次改動的人工程式碼審查風險我評為**中**：三項都通過離線測試與一次獨立審查（審查找出五項缺陷，全部已修），但快捷鍵的時序行為只有實機按得出來。按住模式的使用者升級後會感覺到 0.2 秒的延遲，這是這項功能的本意，但確實是行為改變。

## Questions (batched — each with a suggested default)

- Q-064-1: ③ Sparkle 自動更新與 GitHub Actions 簽章發版要做嗎？

  建議預設：先做 CI 建置與簽章，Sparkle 之後再說。Sparkle 要先決定公證（需要 Apple Developer 帳號跑 notarytool），而且自動更新一旦上線就要長期維護 appcast.xml；CI 可以先獨立帶來好處。

- Q-064-2: ⑤ 把辨識引擎抽成獨立套件要現在做嗎？

  建議預設：先不做。這是跨 26 個檔案的重構，風險在三項建議裡最高，而且現在沒有第二個專案要用這個引擎。等下次要加新引擎時一起做，收益比較實在。

- Q-064-3: ⑥ 本機使用統計要做嗎？

  建議預設：做，但只存每日次數與字數，不存逐字稿。它能回答「誤觸真的減少了嗎」，正好驗證這次的門檻改動。

---

# → 詢問 / A-065 (schsu)

+ Q-064-3 先做，其他兩個先放著

## [RUN-001] 使用統計實作完成 — 2026-12-20 14:25:40 +0800 (A-065)

- 新增 `UsageStatistics.swift`（純邏輯，每日次數／字數／短按次數）、`UsageStore.swift`（`~/.local/share/typelessmlx/usage.json`，0600，保留 365 天）。
- `HotkeyManager` 在成功交付時記一次聽寫、在門檻擋下短按時記一次誤觸；偏好設定「歷史」頁新增 12 週熱力圖、本月合計、開關與清除。
- 新測試在實作補上前無法編譯（確認紅燈），補上後 `./scripts/test-upgrade.sh` 七個測試執行檔全數通過。

## [RUN-002] 獨立審查後修正四項缺陷 — 2026-12-20 14:29:05 +0800 (A-065)

- 字數原本從歷史查回來，歷史被清掉時會記成 0；改為直接帶入交付給貼上器的文字長度。
- 統計檔若含重複日期，原本總計與熱力圖會不一致；改為載入時合併同一天。
- 保留期原本涵蓋 366 天；清除統計原本忽略刪檔失敗，會讓使用者看到空熱力圖但數字下次啟動回來。兩者都已修正，清除失敗會顯示訊息。

# → 回覆 / A-065

* _2026-12-20 14:30:19 +0800_

1. 「Q-064-3 先做，其他兩個先放著」

   本機使用統計已完成。Q-064-1（Sparkle＋CI）與 Q-064-2（引擎抽套件）依你的指示擱置，沒有動任何相關程式。

   偏好設定的「歷史」頁多了「使用統計」區塊：最近 12 週的每日熱力圖（顏色越深代表當天聽寫越多，游標停在格子上看得到日期與數字）、本月的聽寫次數與字數、最常用的一天，以及一個清除按鈕。

   統計裡同時記下**被按壓門檻擋下的誤觸次數**。這正是驗證 A-064 那項改動的數字——輕碰快捷鍵被擋掉幾次，看得到。

   只存日期與四個整數。辨識出來的文字、原文、哪個 App 一律不存，檔案在 `~/.local/share/typelessmlx/usage.json`，權限 0600，保留 365 天，資料不離開這台 Mac。

   一個我自己決定的預設值：**開關預設開啟**。專案慣例是新功能預設關閉，但這項只累加數字、可隨時關閉與清除，預設關掉的話它就永遠不會有資料可看。如果你希望改成預設關閉，說一聲我改。

   不計入次數的情況：辨識失敗、取消、從歷史重試、語音指令改寫（那是改寫既有文字，不是新的聽寫），以及貼上目標變更而文字只留在歷史時。

   設計與追蹤：[design.md](artifacts/A-065/design.md)、[tracker.md](artifacts/A-065/tracker.md)

   已驗證：`./scripts/test-upgrade.sh` 七個測試執行檔全部通過。新測試涵蓋同日合併、裁切界線、區間總計、熱力圖缺值補零與順序，以及編碼後的 JSON 只有四個鍵——也就是「不會存到文字」這件事有測試擋著。

   未驗證：實機。熱力圖是否正確顯示當天數字、關閉後是否停止累加、清除是否歸零，列在 design.md 的 V-1 至 V-3。V-3 同時會驗到 A-064 的門檻。

   尚未發布。CHANGELOG 的 `[Unreleased]` 已補上這項。

   此次改動的人工程式碼審查風險我評為**低**：統計只在交付完成之後才寫入，寫入失敗只記日誌，不影響聽寫或貼上；獨立審查找出的四項缺陷已全部修正。

## Questions (batched — each with a suggested default)

- None.

---

# → 詢問 / A-066 (schsu)

+ 你要編譯完，我才能測吧

## [RUN-001] 建置並安裝 — 2026-12-20 14:40:10 +0800 (A-066)

- `./build-app.sh --install` 完成：`/Applications/TypelessCoreAI.app` 已更新並啟動，版本 1.5.0（build 11），Developer ID 簽章，主執行檔程式碼雜湊數 167（已發布的 1.5.0 為 158，差額就是 A-064 與 A-065 的新程式）。

# → 回覆 / A-066

* _2026-12-20 14:41:23 +0800_

1. 「你要編譯完，我才能測吧」

   對，是我漏了。已經建置並安裝完成，App 也已啟動。

   `/Applications/TypelessCoreAI.app` 現在含 A-064 的三項改動與 A-065 的使用統計。版本號仍是 1.5.0（build 11）——這些功能尚未發布，所以沒有升版本號。

   **簽章變了**，macOS 可能要求重新授權輔助使用與輸入監控。如果按快捷鍵沒反應，到系統設定 → 隱私權與安全性，把 TypelessCoreAI 的「輔助使用」與「輸入監控」關掉再開啟。

   可以測的四件事：

   - **V-1（按壓門檻）**：偏好設定 → 一般，模式改成「按住模式」。輕碰 Right Option——指示器不該亮，麥克風不該開。按住超過 0.2 秒再講話，正常錄音。門檻可以用下方的滑桿調。
   - **V-2（雙擊模式）**：模式改成「雙擊模式」。快速按兩下 Right Option 開始錄音，再按兩下停止。
   - **V-3（中英文空格）**：偏好設定 → 模型，開啟「中文與英數字之間自動加空格」，然後說一句中英混雜的話，看貼出來的文字。
   - **使用統計**：偏好設定 → 歷史，最上面是熱力圖。聽寫幾次之後數字會動；在按住模式輕碰快捷鍵幾次，「門檻擋下 N 次誤觸」也會動。

   已驗證：建置與安裝成功，簽章為 Developer ID（Team K4GSKH5YM9），程式碼雜湊數 167 高於已發布 1.5.0 的 158，確認新程式確實進了這份成品；App 程序執行中。

   未驗證：上面那四項的實際操作，那要你按下去才知道。

## Questions (batched — each with a suggested default)

- None.

---

# → 詢問 / A-067 (schsu)


設定視窗的說明文字靠左對齊。

* _2026-12-20_

1. 「你這邊要靠左對齊吧」「這個頁面還有別的需要修向左對齊的部份」

   `SettingsView.swift` 的說明文字對齊方式本來不一致。少數有 `.frame(maxWidth: .infinity, alignment: .leading)`，多數沒有，所以在 macOS Form 裡置中，長句還被截成一行加省略號。

   加了兩個共用元件：`settingsNote()` view modifier 與 `sectionFooter(_:)`。兩者都設定 `fixedSize(vertical:)`、`multilineTextAlignment(.leading)` 與靠左 frame。六處 Section footer 改用 `sectionFooter`，29 處 caption 說明文字改用 `settingsNote()`。

   已驗證：`swift build -c release` 通過，`./build-app.sh --install` 完成，新版已安裝。
   未驗證：實際畫面，要你開偏好設定看一眼。

## Questions (batched — each with a suggested default)

- None.

2. 「這次的版本號要設 1.6.0」

   `TypelessMLX/Info.plist`：`CFBundleShortVersionString` 1.5.0 → 1.6.0，`CFBundleVersion` 11 → 12。

   已驗證：重新建置安裝後，`/Applications/TypelessCoreAI.app` 讀到 1.6.0（build 12）。

3. 「更新上 GitHub 然後好好寫 Release Note」

   已發布：https://github.com/rock74710/TypelessCoreAI/releases/tag/v1.6.0（Latest）

   私有 repo：`feat/apple-speech-transcriber` 推上 origin，再 `--no-ff` 合併進 main 並推送（`ec8733c..c638fcc`）。新增 `release-notes/TypelessCoreAI-1.6.0.md`，CHANGELOG 的 `[Unreleased]` 結成 `[1.6.0]`。

   公開 repo：公開樹重設到 `origin/main` 後同步 12 個檔案（8 個修改、4 個新檔：`DoubleTapDetector.swift`、`UsageStore.swift`、`CJKSpacing.swift`、`UsageStatistics.swift`），推上 `101da7b..574e62b` 與標籤 `v1.6.0`，快轉，未 force push。依既有做法未同步 `CHANGELOG.md` 與 `release-notes/`。

   **第一次打包攔下一個問題**：`build-app.sh` 的預設識別碼回退選到 Apple Development，和 A-057 那次一樣。已刪除該 DMG，改用 `SIGN_IDENTITY="Developer ID Application: Jungle Tech LLC. (K4GSKH5YM9)"` 重新建置。

   已驗證：公開樹 `./scripts/test-upgrade.sh` 七個測試執行檔全部通過；App 與 DMG 皆為 Developer ID 簽章，App 旗標 `0x10000(runtime)`，`codesign --verify --deep --strict` 通過，DMG 含安全時間戳記；從 GitHub 下載資產後 `shasum -c` 通過；Latest release 為 v1.6.0。

   未驗證：實機手感。門檻、雙擊、空格與熱力圖那四項離線測不出來。未公證。

## Questions (batched — each with a suggested default)

- None.
