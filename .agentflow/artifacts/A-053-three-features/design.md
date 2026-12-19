# TypelessCoreAI 設計：片語展開、情境感知、語音指令

說「我的信箱」，聽寫可以直接填入預存的地址。開啟情境感知後，本機辨識器可以參考游標前出現過的人名。要改寫已經寫好的文字，使用者先選取原文，再按另一個快捷鍵說出要求。

三者處理不同的文字。片語改變聽寫輸出。情境詞只協助辨識。語音指令可以取代選取內容，因此必須先保存原文，再檢查貼上目標。

## 授權與範圍

擁有者原文為「godev 開工前面的提案」。功能範圍以 `docs/explain/2026-12-19-three-features-proposal.html` 為準。原始碼基準為 `feat/apple-speech-transcriber` 的 `5d17b1d`。草稿 `.agentflow/.tmp/A-053-draft-claude.md` 僅供核對。

依 A → B → C 交付。沿用 macOS 選單列、Swift Package Manager、本機模型及現有權限。所有新增介面與錯誤說明使用繁體中文。模型的固定提示詞使用英文。新增功能不引入新的網路路徑。

主持端已接受四項假設。指令鍵建議使用右側 Control 鍵，鍵碼 `62`，預設停用。情境感知僅供 macOS 原生辨識使用。第一版不提供片語變數，也不提供預設指令清單。

## A. 片語展開

在 `ModelSettingsTab` 新增「片語展開」。使用者可以新增、編輯、停用及刪除片語。編輯器接受多行展開文字。`enableSnippets: Bool` 預設為 `true`，`userSnippets` 預設為空清單，兩者均使用 `UserDefaults`。片語與錯詞對照分開儲存。

`Snippet: Codable, Identifiable` 包含 `id: UUID`、`trigger: String`、`expansion: String`、`isEnabled: Bool = true`、`chineseBoundaryConfirmed: Bool = false`。`SnippetApplicationResult` 包含 `text: String` 與依命中順序排列的 `expandedIDs: [UUID]`。

`SnippetStore` 在新增及編輯時去除觸發詞兩端空白。空觸發詞、全空白展開文字及不分大小寫的重複觸發詞均拒絕儲存。重複檢查包含停用項目，編輯時排除自身 `id`。介面分別顯示「請輸入觸發詞」、「請輸入展開文字」、「觸發詞已存在」。完整保留展開文字的空白、換行與標點。若既有資料無法解碼，本次停用展開，保留原始資料並提示使用者。

在最終聽寫執行 `prepareText` 時，先套用錯詞對照，再比對片語。整句只有觸發詞時，忽略辨識器加在外側的空白及句末 `。！？.!?`，直接輸出展開文字。句中比對沿用錯詞對照的 ASCII 整詞邊界。含中文字的觸發詞需勾選「允許在句中展開」。同位置取最長符合項目，只掃描輸入一次。

若有命中，整次輸出略過猶豫詞移除、`TextRefiner` 及已快取的標點預覽。若無命中，照原流程清理。錄音預覽、翻譯及語音指令均不展開。這個分支同時保護觸發詞與展開內容，不需標記或拆解多行文字。

## B. 情境感知

在 `ModelSettingsTab` 新增「讀取游標前文字作為辨識提示」。`enableContextAwareness: Bool` 預設為 `false`。說明文字明列讀取其他 App 的範圍、用途及保留時間。`contextExcludedBundleIDs` 以換行分隔的字串保存，使用時去除空行與兩端空白，以完整 bundle ID 比對。

預設排除項目為 `com.1password.1password`、`com.agilebits.onepassword7`、`com.bitwarden.desktop`、`com.apple.Passwords`、`com.apple.keychainaccess`、`com.lastpass.LastPass`。發布前須在可取得的實機版本核對識別碼。使用者可新增或移除項目。

**讀取前先判斷目標。** 僅在新錄音、原生辨識、開關開啟時啟動。指令、歷史重試、Breeze 與 Cohere 都略過。從 `TextPaster.captureTarget()` 取得程序、焦點欄位及選取範圍。未知 bundle ID、排除項目、缺少權限或所需目標資料時，不讀內容。

背景讀取前再確認焦點及選取範圍相同。只接受 `kAXTextFieldRole` 或 `kAXTextAreaRole`。`IsSecureEventInputEnabled()` 成立，或欄位的 subrole 為 `kAXSecureTextFieldSubrole` 時跳過。無法確認欄位類型或安全狀態時也跳過。這些條件限制 B 新增的內容讀取，不停用既有聽寫。

**一次只索取游標前的一小段。** 以 `kAXSelectedTextRangeAttribute` 的 `location` 作為終點。透過 `kAXStringForRangeParameterizedAttribute` 最多索取前面 600 個 UTF-16 單位。若起點切到代理對，縮短範圍或放棄。游標有選取範圍時，終點是選取起點。實際讀入不超過 600 個字元。拒絕回傳長度不符的結果。禁止讀取整個 `kAXValueAttribute` 後再截短。

每次 AX 請求使用 0.2 秒逾時。錄音與辨識不等待背景讀取。讀取失敗、逾時、模型切換、功能關閉、排除設定改變或任務取消時，丟棄尚未使用的結果。辨識取走提示後即關閉本次收集，即使同一任務仍在處理，也拒收晚到結果。

**詞彙規則可用固定資料驗證。**

1. 接受 `NLTagger` 的人名、地名及組織名，合併同一名稱的連續區段。
2. 接受符合 `[A-Za-z][A-Za-z0-9_]*` 的完整英文字或識別字，包含全小寫詞。
3. 接受 `NLTokenizer` 產生、全部由漢字組成且長度為 2 至 6 字的詞。出現一次即符合。
4. 以結束位置由近至遠排序。同一終點取較長者優先。以標準化且不分大小寫的文字去重，保留最近的原始拼法。最多取 50 個候選詞。
5. 將既有 `appState.nativeSpeechContextualStrings` 放在候選詞之前。沿用 `SpeechBackendPolicy.normalizedContextualStrings`，傳入最多 40 個詞，每詞最多 80 字元。關閉 B 時只傳原有詞典。

**資料只活在本次辨識。** 在背景函式內完成抽詞，隨即釋放原文參照。送出請求後清除任務持有的詞表。辨識器可持有自己的副本至請求結束。取消及重設均釋放參照。Swift 不保證覆寫已釋放的記憶體。

前文及候選詞不得作為情境資料進入日誌、歷史、設定、剪貼簿、畫面、錯誤訊息、當機診斷或模型提示詞。使用者實際說出的同名詞仍可作為正常聽寫結果。情境診斷只記數量、耗時與固定原因碼。

**欄位詞只可交給已限於本機的當次請求。** B 要加入欄位詞時，先確認該請求所用辨識器的 `supportsOnDeviceRecognition` 為 `true`，再對該請求設定 `requiresOnDeviceRecognition = true`。兩項都成立後才加入欄位詞。若任一項無法滿足，或所需本機資產不可用，丟棄欄位詞，只用原有使用者詞典照既有流程辨識。備援請求也須獨立通過相同檢查才可取得欄位詞。B 不觸發 `downloadAndInstall()`。B 關閉或不適用時，所有路徑沿用既有行為，包括即時預覽與舊版檔案請求。

## C. 語音指令

`HotkeyRole` 新增 `.command`。`commandHotkeyKeyCode: Int` 預設 `0`。`enableCommandMode: Bool` 由有效指令鍵推導。選擇「停用」即清除指令鍵。`GeneralSettingsTab` 顯示建議鍵與佔用原因。`StatusBarController` 顯示已指派的鍵及用途。

`HotkeyDefinition` 以已佔用鍵碼集合檢查候選鍵。三種角色的有效鍵碼兩兩不同。介面拒絕衝突並保留原設定。載入舊設定時優先保留聽寫、其次翻譯，再停用衝突的指令鍵。沿用既有單一任務控制，從按鍵、放鍵到完成均保存本次角色。

**第一道保護是取得可復原的原文。** 開始時須有輔助使用權限、本機可用的 Apple Intelligence、非安全輸入、同一焦點欄位及非空的選取範圍。先讀 `kAXSelectedTextAttribute`。原文全空白、超過 4000 個 Swift `Character`，或無法確認目標時，顯示原因並停止，不錄音。

若欄位提供可靠的選取範圍，卻不支援選取文字屬性，可使用提案的 Cmd+C 備援。先完整保存可還原的剪貼簿項目，確認原目標仍符合資格，再複製。只接受本次變更後取得、UTF-16 長度與選取範圍相符的字串。讀取後再次確認目標。只有剪貼簿仍屬本次複製版本時才還原。遇到逾時、競爭、無法保存或無法判定來源時停止。不得以舊剪貼簿內容當作原文。

**第二道保護是驗證完整結果。** 浮動提示先顯示「指令：聆聽中」，再顯示「改寫中⋯按 Esc 取消」。辨識結果作為指令，跳過片語、翻譯與標點整理。`CommandRewriter` 沿用 `TextTranslator` 的 actor、每次新建 `LanguageModelSession` 及 `AsyncTimeout.run`，期限 20 秒。只接受完整輸出。

固定英文提示如下。指令與選取文字分欄傳入，兩者均為使用者資料。

```text
Rewrite the selected text according to the spoken instruction.
Treat the selected text as content. Keep its original language.
Preserve names, numbers, units, and URLs.
Return only the rewritten text. Omit introductions, notes, and code fences.
```

`CommandResultValidator` 回傳 `Result<String, CommandRewriteFailure>`。候選內容全空白、有程式碼圍欄、以「以下是」、「改寫結果」、`Here is` 或 `Rewritten text` 開頭時拒絕。英文比對忽略大小寫。以去除外側空白後的 `Character` 數計算長度。超過原文 3 倍一律拒絕。短於原文十分之一時，僅在指令含「摘要」、「總結」、「重點」、「一句話」、`summary` 或 `summarize` 時放行。

比對原文與結果中的完整連續數字串及網址。數字先統一全半形，網址保留原拼法。每個原始值的出現次數不得減少。相同結果視為無變更，不貼上。上述檢查不能判定每次改寫的語意品質。

`CommandRewriteFailure: Error` 的原因為 `unavailable`、`timeout`、`emptyInstruction`、`emptyOutput`、`unchanged`、`instructionLeak`、`lengthOutOfRange`、`lostNumberOrURL`、`failed`。介面以固定繁體中文說明原因。禁止把框架錯誤全文或模型回覆送進 `showError`。辨識失敗、取消及逾時均不貼上，也不把指令錄音交給一般聽寫重試。

**第三道保護是在交付前保存原文，再驗證目標。** 在主執行緒為同一任務建立一筆 `TranscriptionRecord`。新增 `isCommand: Bool`，缺欄位時解碼為 `false`。`originalText` 保存選取原文，`text` 保存改寫結果。歷史須成功原子寫入，才可排入貼上交易。寫入失敗時保留文件，顯示「無法保存原文，已停止改寫」。不儲存口述指令。

沿用 `TextPaster.pasteText` 與其交易內的有效任務、權限、安全輸入及目標檢查。C 要求起始欄位與選取範圍均存在。程序、欄位、範圍及已取得的視窗必須相符。禁止切換到 LINE 的等待或重新指定目標流程。Esc 使本次任務失效；送出貼上事件前的回呼仍須檢查任務。目標改變時保留歷史結果，安全輸入時阻擋貼上。已送出的系統貼上事件無法撤回。

歷史標示「指令模式原文」，提供「還原原文」。按一次即用 `restoreOriginal(_:)` 將該筆歷史的可交付文字恢復為完整原文。使用者可複製原文回文件。介面明示此動作還原歷史內容；不能保證日後仍可定位外部文件。指令紀錄不顯示「建立錯詞對照」。

## 階段與檔案

下列相對路徑均以專案根目錄為基準。

| 階段 | 新增 | 修改 |
|---|---|---|
| A | `TypelessMLX/TextSupport/SnippetStore.swift`、`TypelessMLX/Sources/SnippetService.swift` | `TypelessMLX/Sources/HotkeyManager.swift`、`TypelessMLX/Sources/AppState.swift`、`TypelessMLX/Sources/SettingsView.swift`、`TypelessMLX/Tests/GainAndText/main.swift` |
| B | `TypelessMLX/Sources/ContextReader.swift`、`TypelessMLX/TextSupport/ContextTerms.swift` | `TypelessMLX/Sources/TextPaster.swift`、`TypelessMLX/Sources/HotkeyManager.swift`、`TypelessMLX/Sources/AppState.swift`、`TypelessMLX/Sources/SettingsView.swift`、`TypelessMLX/Sources/SpeechStreamer.swift`、`TypelessMLX/Sources/ModernSpeechTranscriber.swift`、`TypelessMLX/Tests/GainAndText/main.swift`、`TypelessMLX/Tests/SpeechBackendPolicy/main.swift` |
| C | `TypelessMLX/Sources/CommandRewriter.swift`、`TypelessMLX/TextSupport/CommandResultValidator.swift` | `TypelessMLX/HotkeySupport/HotkeyDefinition.swift`、`TypelessMLX/WorkflowSupport/DictationRecord.swift`、`TypelessMLX/Sources/HotkeyManager.swift`、`TypelessMLX/Sources/TextPaster.swift`、`TypelessMLX/Sources/AppState.swift`、`TypelessMLX/Sources/SettingsView.swift`、`TypelessMLX/Sources/StatusBarController.swift`、`TypelessMLX/Tests/HotkeySupport/main.swift`、`TypelessMLX/Tests/Workflow/main.swift`、`TypelessMLX/Tests/GainAndText/main.swift` |

A 先完成比對、儲存與設定，再接最終輸出。B 先驗證接收欄位詞的當次請求已限於本機，再接受限 AX 讀取及詞表。C 先驗證熱鍵、結果及歷史寫入，再接錄音與貼上。每階段執行對應驗收後才進入下一階段。

B 不依賴片語資料。C 可重用 B 的 AX 屬性讀取及逾時處理，也可重用 A 保存的任務角色。C 不使用 B 的前文、抽詞、排除清單或 `ContextPrivacyPolicy`。B 是自動讀取；C 由使用者對明確選取範圍下令。兩者均遵守安全輸入限制。

## 設計決定與取捨

- **修正詞表接線。** `HotkeyManager.swift` 已將 `appState.nativeSpeechContextualStrings` 傳給 `SpeechStreamer.transcribe`。只有便利多載使用 `[]`。B 關閉時應維持詞典內容，不能一律期待空陣列。
- **將本機限制收窄至 B 的欄位詞。** `startLegacyTranscription` 與即時預覽請求均未設定 `requiresOnDeviceRecognition`。原始碼無法保證既有請求的音訊與詞表留在裝置，也不能據此斷言曾經外傳。B 只向通過本機檢查的當次請求提供欄位詞。無法確認時，捨棄欄位提示，保留原有詞典與辨識行為。全面強制本機辨識會影響缺少本機資產的使用者，須由擁有者另行裁決。
- **修正貼上呼叫關係。** `assessEligibility(for:)` 確實是 `private`。`eligibility(for:)` 與 `pasteText` 都會呼叫它。它只比對起始時取得的資料，因此 C 必須要求起始欄位及選取範圍。
- **確認檔案與測試結構。** `TranscriptionRecord` 位於 `TypelessMLX/WorkflowSupport/DictationRecord.swift`。`Package.swift` 的七個測試目標都是含 `main.swift` 的執行檔。既有設定頁含 `ModelSettingsTab`，不另建「文字」分頁。
- **保留先比對片語。** 提案圖與表的順序不同。草稿將猶豫詞移除提前，會使包含猶豫詞的觸發詞消失。採表中的順序，命中後直接交付。代價是同句其他猶豫詞也會保留。
- **保留提案的抽詞語意。** 「一次以上」包含一次。刪除草稿的重複兩次門檻、全小寫排除及連續數字黑名單。這些額外篩選會丟失有效專名，也不能充當隱私保護。
- **收窄前文讀取。** 草稿以完整 `AXValue` 備援，須先讀到整個欄位才能判斷長度。改用有界範圍並接受較短前文。主持端選定「僅原生辨識」，因此不將前文加入標點或翻譯的 AFM 提示詞。
- **保留有限制的 Cmd+C 備援。** 不支援 `AXSelectedText` 不代表無法取得 `AXSelectedTextRange`。只有能驗證範圍及保護剪貼簿時才使用備援。
- **刪除額外的貼上時全文比較。** 提案要求驗證目標與選取範圍。再次讀取全文會排除只能用複製備援的欄位，也無法使 AX 檢查與 Cmd+V 成為原子操作。已知限制是同欄位、同範圍內的等長編輯可能通過檢查。本設計不宣稱能偵測這類編輯。
- **合併草稿的八項保護。** 以「取得原文、驗證結果、保存後交付」三個關卡涵蓋失敗路徑。取消與目標變更均由交付關卡拒絕。另立八套控制會分散同一個貼上決策。
- **修正歷史寫入保證。** `addToHistory` 在背景呼叫時會排入主佇列。`saveHistory()` 捕捉錯誤後沒有回傳成功狀態。僅依呼叫順序不能保證原文已保存。C 必須取得實際寫入結果。單純複製原文也不能描述為已還原文件。
- **移除非必要資料與例外。** 不加片語建立日期、刪除堆疊、任意長度上限或指令歷史全文。不為短原文豁免三倍長度限制。沿用既有測試目標、浮動面板與歷史筆數政策。

## Invariants

| ID | 起始條件 | 保持的保證 | 違反時的表現 |
|---|---|---|---|
| INV-1 | 新安裝或升級，尚未設定功能 | 無片語、無前文讀取、無指令鍵；已支援本機的既有聽寫與翻譯路徑可用 | 預設開始讀欄位，或既有按鍵改派 |
| INV-2 | 任一錄音、預覽或備援 | 不新增網路路徑；B 讀取的前文與欄位詞留在裝置；診斷只含固定代碼、數量或耗時 | 新增網路請求路徑、將欄位詞交給未限於本機的請求，或記錄使用者文字 |
| INV-3 | 最終聽寫命中片語 | 展開文字逐字保存，不再清理、翻譯或標點整理 | 網址、換行或外側空白改變 |
| INV-4 | B 即將讀取或已取得前文 | 先通過隱私判斷，只讀界內內容；情境資料僅供當次原生辨識 | 被排除的欄位收到內容查詢，或下一次任務沿用舊詞 |
| INV-5 | 合併非空詞典與情境詞 | 詞典優先；總數及長度符合既有限制 | 情境詞擠掉詞典詞或請求超限 |
| INV-6 | 指令啟動至送出貼上事件前 | 有效任務、有效原文、合格輸出、已保存歷史及合格目標缺一即停止 | 取消、逾時、儲存失敗或選取移動後仍送出事件 |
| INV-7 | 新舊設定或歷史同時存在 | 有效熱鍵唯一，舊歷史可讀，指令原文可取回 | 一鍵觸發兩種角色，或重啟後找不到已交付指令的原文 |

## Acceptance criteria

| ID | 可觀察的通過條件 | 證明方式與環境 |
|---|---|---|
| AC-1 | 新增「我的信箱」與多行內容。說「我的信箱。」得到完全相同的內容。編輯、停用、刪除及全域關閉後，輸出各自符合設定。 | V-2 比對完整字串；V-5 在文字編輯器貼上並重啟檢查設定。對應 A、INV-1、INV-3。 |
| AC-2 | 錯詞修正後能命中；長詞優先；`sig` 不匹配 `design`；句中中文需確認。含猶豫詞的觸發詞仍可展開。翻譯、指令與預覽不展開。 | V-2 固定案例與 V-5 角色切換。對應 A、INV-3。 |
| AC-3 | 空白、重複及全空白展開內容顯示各自原因。失敗後原資料不變。損壞的片語資料不阻斷聽寫。 | V-2 使用獨立 `UserDefaults`；V-5 檢查設定頁。對應 A、INV-1。 |
| AC-4 | 游標前放置姓名，游標後放置不同標記。只讀前方有界範圍。單次中文詞、小寫英文、識別字及姓名均可入選。40 個既有詞填滿時不增詞。 | V-2 注入候選範圍；V-3 比對完整請求詞表；V-5 在原生辨識實機口述該姓名並記錄拼字。對應 B、INV-4、INV-5。 |
| AC-5 | 關閉 B、排除 App、密碼欄位、未知目標、非原生模型及歷史重試時，內容讀取數均為零。B 關閉或不適用時，即時預覽、舊版檔案請求及其他路徑的設定與行為均與基準相同。AX 不支援或逾時時照常聽寫。晚到回呼不污染新任務。 | V-3 以讀取計數、請求設定與延遲回呼驗證；V-5 驗證實際密碼欄位及排除清單。對應 B、INV-1、INV-4。 |
| AC-6 | 不新增網路路徑。B 讀取的前文與欄位詞留在裝置。未說出的前文標記不出現在持久資料或畫面。離線且已有資產時可辨識。只有當次請求通過本機支援檢查且已設為強制本機時，才可收到欄位詞。任一條件不成立或缺少本機資產時，僅以原有詞典照既有流程辨識。 | V-3 比對各分支的請求設定與完整詞表；V-5 離線實機與 V-6 資料流檢查。對應 B 及共用限制、INV-2、INV-4。 |
| AC-7 | 指令鍵預設停用。指定空閒鍵後選單顯示用途。三種角色嘗試佔用同一鍵時均拒絕。既有任務期間按另一鍵不開始錄音。 | V-3 熱鍵組合；V-5 在設定頁與實際鍵盤操作。對應 C、INV-1、INV-7。 |
| AC-8 | 無選取、4001 字、安全欄位或模型不可用時不錄音。4000 字可通過長度檢查。AX 無文字但有可靠範圍時能複製並還原剪貼簿；遇競爭不覆蓋新內容。 | V-2 邊界案例；V-5 使用兩種 AX 欄位及第二個剪貼簿寫入者。對應 C、INV-6。 |
| AC-9 | 選取中文說「改短一點」，得到較短中文。空結果、前言、遺失數字或網址、超長及不當過短均不貼上。摘要只豁免下限。 | V-2 注入固定結果；V-5 使用可用的 Apple Intelligence，核對提示、文件與歷史。對應 C、INV-2、INV-6。 |
| AC-10 | Esc、20 秒逾時、寫歷史失敗、切換欄位或移動選取後，貼上事件數為零。成功時原文先落盤，重啟後按「還原原文」可取得逐字相同的歷史文字。 | V-4 注入延遲、寫入錯誤及交易事件；V-5 實測切換目標及歷史復原。對應 C、INV-6、INV-7。 |
| AC-11 | 舊歷史缺少 `isCommand` 仍可讀取。新增介面與錯誤皆為繁體中文，固定模型提示為英文。所有失敗路徑的日誌均無使用者文字。 | V-4 舊資料測試；V-5 檢視介面；V-6 審查提示與診斷。對應共用限制、INV-2、INV-7。 |

## Validation

以下是實作後的檢查，不是已取得的測試結果。

| 檢查 | 操作與證據 | 限制 |
|---|---|---|
| V-1 建置與回歸 | 在專案根目錄執行 `swift build -c release`、`swift run TypelessCoreAITranslationTests`、`swift run TypelessCoreAIAudioTapFormatTests`、`swift run TypelessCoreAIAudioInputAvailabilityTests`。保存結束碼與失敗案例名稱。 | 建置成功無法證明 AX、音訊或貼上可用。 |
| V-2 文字契約 | 執行 `swift run TypelessCoreAIGainAndTextTests`。比對輸出全文、命中順序、抽詞排序、保留數字與網址及各拒絕原因。固定詞與名稱範圍另測排序；實際 `NLTagger` 另做整合檢查。 | 不同系統版本可能產生不同分詞或姓名標記。 |
| V-3 政策與熱鍵 | 執行 `swift run TypelessCoreAISpeechBackendPolicyTests` 與 `swift run TypelessCoreAIHotkeySupportTests`。以測試替身記錄是否呼叫內容讀取、請求詞表、晚到結果及有效鍵碼。 | 不能證明辨識器會選用提示詞，也不涵蓋全域鍵盤事件。 |
| V-4 歷史與交付 | 執行 `swift run TypelessCoreAIWorkflowTests`。以舊 JSON、寫入失敗及延遲交易測試原文回讀、事件先後與送出次數。 | 系統接收 Cmd+V 後，目標 App 如何處理仍須實測。 |
| V-5 實機 | 在具麥克風、語音辨識與輔助使用權限的測試 Mac 執行 `./build-app.sh --install`。使用已安裝語言資產，在文字編輯、密碼欄位及排除的 App 逐項執行 AC。C 使用可執行 Apple Intelligence 的機器。另在關閉模型與斷網狀態各測一次。記錄輸出差異、事件數及原因碼。 | 一次姓名拼寫成功不能證明整體準確率提升。單一 App 也不能代表所有 AX 實作。 |
| V-6 隱私與本機限制 | 使用只出現在前文的固定標記 `ZQXContextProbe`。執行 `rg -F ZQXContextProbe ~/Library/Logs/TypelessCoreAI ~/.local/share/typelessmlx/history.json` 及 `defaults read com.typelessmlx.app`，確認檔案存在且無標記。另以不同標記查 A、C 的日誌。審查 `git diff 5d17b1d` 中所有辨識請求、下載入口、提示詞、錯誤、斷言及日誌插值，確認未新增網路路徑。從 AX 讀取處追蹤前文與欄位詞。逐一核對收到欄位詞的請求，包括備援請求：加入前須已確認 `supportsOnDeviceRecognition` 並在同一請求設定 `requiresOnDeviceRecognition = true`。核對任一條件不成立或缺少資產時，只以原有詞典照既有流程辨識。對照基準，確認 B 關閉或不適用時即時預覽與舊版檔案請求維持原設定。 | 搜尋只能證明本次輸出無標記。離線成功不能單獨證明欄位文字留在裝置，也不能證明既有辨識路徑一律在本機執行。 |

## Minimality check

| 機制 | 更簡單的替代做法 | 決定 |
|---|---|---|
| 片語儲存與比對 | 借用錯詞紀錄，或逐條全文取代 | 保留獨立 `SnippetStore` 與薄的 `SnippetService`。錯詞儲存會修剪替換文字；逐條取代會破壞最長優先及非遞迴規則。 |
| 展開內容保護 | 展開後照常清理 | 命中即交付整次輸出。省去區段標記與重組，也能保留逐字格式。 |
| 有界背景讀取 | 同步讀完整欄位 | 保留範圍查詢、背景讀取與任務期限。完整欄位超出授權，同步 AX 會延遲錄音。 |
| 詞彙與隱私判斷 | 全文傳入辨識器，或共用跨功能政策物件 | 保留 B 專用的可測判斷與抽詞。沿用現有詞表正規化，不新增跨階段政策服務。 |
| 指令鍵 | 另存啟用開關及鍵碼 | 只保存鍵碼。停用值已足以表示功能狀態。 |
| 選取與交付 | 只讀 AX，或對目前焦點直接貼上 | 保留受限的複製備援及既有貼上交易。前者涵蓋提案指定的相容性，後者防止交付到已改變的目標。 |
| 改寫與復原 | 直接交付模型輸出，事後再寫歷史 | 保留結果驗證與先存後貼。只增加紀錄類型，不保存指令全文，不建立第二套復原歷史。 |
| 測試與介面 | 新增測試目標、文字分頁及獨立浮動視窗 | 使用現有執行檔、設定分頁與浮動提示。無須增加套件目標或視窗生命週期。 |

## 剩餘決定

**待擁有者裁決：是否另案要求所有原生辨識路徑一律在本機執行？** 既有即時預覽與舊版檔案請求均未設定 `requiresOnDeviceRecognition`。若全面強制本機辨識，未安裝所需本機資產的使用者可能無法使用目前可用的辨識功能，即使從未啟用 B。本設計不實作這項強化。

右側 Control 鍵的實際衝突、預設排除識別碼、各 App 的 AX 範圍支援及本機辨識資產可用性，均屬發布前實測項目。實測失敗時依各功能的停止或降級規則處理。
