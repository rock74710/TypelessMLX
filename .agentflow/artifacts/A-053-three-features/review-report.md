**結論：目前不建議接受。** 主要缺陷有四個：

1. 現代辨識路徑沒有任何本機檢查，就收到欄位詞。
2. 舊版路徑強制本機辨識失敗時，不改用只含詞典的請求重試，聽寫直接失敗。
3. 指令模式驗證的是第一次擷取的目標，貼上用的卻是第二次擷取的目標。
4. 原文少於 12 字時，三倍長度上限被跳過，違反設計。

已保存原文、取消、逾時、晚到結果這幾條保護都成立，選取原文在貼上前一定先寫入磁碟。

## 檢查範圍與限制

- 讀過完整 patch，並對照目前檔案：`HotkeyDefinition.swift`、`AppState.swift`、`CommandRewriter.swift`、`ContextReader.swift`、`HotkeyManager.swift`、`SettingsView.swift`、`SnippetService.swift`、`SpeechStreamer.swift`、`StatusBarController.swift`、`TextPaster.swift`、`SpeechBackendPolicy.swift`、`CommandResultValidator.swift`、`ContextTerms.swift`、`SnippetStore.swift`、`DictationRecord.swift`、四個測試的 `main.swift`。
- 另外讀了 patch 沒有修改的 `ModernSpeechTranscriber.swift`。設計的檔案表列出要修改它，patch 卻沒有動。
- **規則缺口：** 在 `~/.claude` 下找不到 agentflow 的 `references/project-rules.md`，`.agentflow/rules.md` 也不存在。我沒有猜路徑。本次只讀不寫，沒有寫入共用紀錄，也不提供不變式的認可。
- 我沒有執行建置或測試，也沒有做任何實機操作。

## 行為缺陷

**B1（高）現代辨識路徑的欄位詞沒有經過本機檢查。**
- `SpeechStreamer.swift:192-200` 把欄位詞直接併入 `ModernSpeechTranscriber.transcribe`，唯一的依據是一行註解。
- 這個請求會先執行 `ensureAssets`，見 `ModernSpeechTranscriber.swift:190-226`。缺少資產時它會呼叫 `downloadAndInstall()`，下載完成後照樣使用欄位詞。
- 這違反 AC-6 的「缺少本機資產時丟棄欄位詞」，也不符合設計要求的「先確認 `supportsOnDeviceRecognition` 再設定 `requiresOnDeviceRecognition`」。
- SpeechAnalyzer 依 Apple 架構應該是在本機執行，所以實際外洩機率低。但程式碼沒有證明這件事，主持端也沒有記錄這項偏離。
- 最簡單的修正：呼叫前先查 `SpeechTranscriber.installedLocales`，已含該語系才傳欄位詞，否則只傳詞典。

**B2（中）舊版路徑強制本機後，失敗就整次聽寫失敗。**
- `SpeechStreamer.swift:291-296` 在 `supportsOnDeviceRecognition` 為真時設定 `requiresOnDeviceRecognition = true`。
- 若本機語言資產沒有安裝，請求會出錯，接著由 `completeTranscription(.failure)` 直接結束，見第 318-327 行。程式不會改用只含詞典的請求重試。
- 結果是開啟 B 之後，原本可以成功的聽寫會失敗。這違反 AC-6 的「僅以原有詞典照既有流程辨識」。

**C1（中）指令模式擷取兩次目標，驗證與貼上用的不是同一個。**
- `commandSelection` 在 `HotkeyManager.swift:479` 自行擷取一次目標，並在這次擷取上檢查欄位和選取範圍。
- 實際貼上用的是 `HotkeyManager.swift:264` 第二次擷取的 `target`。
- 如果第二次擷取沒有取得欄位或選取範圍，`assessEligibility` 只比對 pid，見 `TextPaster.swift:196-213`。文字可能貼到同一個 App 裡的其他欄位。
- 機率低。原文已經先存進歷史，所以內容可以取回。
- 修正方式：讓 `.ready` 一併回傳 `PasteTarget`，再把它指定給 `target`。也可以順便檢查 `selection.utf16.count == target.selection.length`。

**C2（中）短原文跳過長度檢查。**
- `CommandResultValidator.swift:44,87` 規定原文少於 12 字時，上下限都不檢查。
- 設計的 Minimality 段明寫「不為短原文豁免三倍長度限制」。
- 例子：選取「好」再說「寫一篇」，可能貼上數千字，取代原本的選取。

**C3（低）程式碼圍欄被剝除後放行。**
- `CommandResultValidator.swift:77-81` 先呼叫 `stripWrappers` 再做檢查，測試也預期圍欄輸出會通過。設計要求的是「有程式碼圍欄時拒絕」。
- `stripWrappers` 也會剝掉外層的「」與 ""。如果使用者選取的原文本身帶引號，引號會遺失。
- 驗證器還會修剪外側空白。如果選取範圍含結尾換行，貼上後這個換行會消失。

**D1（中）預設關閉時，每次開始錄音仍多做同步 AX 呼叫。**
- `ContextReader.swift:22-34` 在 `decide` 之前就建立 `ContextReadRequest`。建立時會在主執行緒上同步呼叫 `secureInputActive`（含 `focusedField`）、`fieldLooksSecure` 和 `fieldRole`。
- 這幾個呼叫都沒有設定 0.2 秒逾時。遇到卡住的 App 時，錄音開始會被延遲。
- 修正方式：先判斷開關、模型和角色，通過後才讀取 AX 資料。

**B3（低）`fieldLooksSecure` 把「讀不到 subrole」當成非密碼欄位。**
- 見 `TextPaster.swift:74-78`。這與函式自己的註解相反，也違反設計的「無法確認安全狀態時跳過」。
- 實際風險低，因為 `captureTarget` 已經先擋下安全輸入。修正時應區分「沒有這個屬性」和「讀取失敗」。

**B4（低）B 的幾項收集規則沒有實作。**
- 辨識取走詞表後，沒有關閉收集。晚到的結果仍會寫回 `taskContextTerms`（`HotkeyManager.swift:274-277`），直到 `resetState` 才清除，但不會外流。
- 背景讀取前沒有再確認焦點和選取範圍。
- 起點切到代理對時，沒有縮短範圍或放棄。

**A1（低）片語資料損壞時，新增會回報成功但什麼都沒存。**
- 資料無法解碼時，`add` 回報成功，但 `persistLocked` 直接返回（`SnippetStore.swift:272-273`），清單也維持空白。
- 這時應該拒絕新增、編輯和刪除。

## 不受支持的說法

- `SpeechStreamer.swift:192` 的註解寫著「runs against installed on-device assets」。實際上這個請求可能先下載資產，見 B1。
- 設定頁說明寫「只抽出人名與專有名詞」（`SettingsView.swift:490`）。實際抽出的還有所有小寫英文字，以及任意 2 到 4 字的漢字片段。對隱私說明來說，這個描述太窄。
- `availableCommandHotkeys` 只用一行固定文字說明，沒有逐鍵顯示被誰佔用。「佔用原因」的要求只算部分達成。

## 隱私邊界（B）

- **`decide` 的判斷順序正確。** 所有拒絕條件都排在讀取之前，包括開關、模型、角色、重試、安全輸入、密碼欄位、目標、bundle ID、排除清單和角色類型。
- **讀取範圍有界。** 只用 `kAXStringForRangeParameterizedAttribute` 讀游標前最多 600 個 UTF-16 單位（`TextPaster.swift:97-115`），從不讀取整個 `AXValue`。
- **日誌、歷史、`UserDefaults`、浮動提示、錯誤訊息都沒有收到欄位文字。** 我用 grep 查過所有含插值的日誌，只看到數量和固定代碼。
- **唯一的逃逸點是現代辨識請求（B1）。** 它沒有經過程式內的本機證明。

## 選取安全（C）

- **錄音前就先拒絕不合格的情況：** 無選取、超過 4000 字、安全欄位、模型不可用。
- **保存順序正確：** `addToHistoryVerified` 成功之後才貼上（`HotkeyManager.swift:541`）。
- **取消與晚到結果都被擋下：** Esc、逾時、晚到結果都由 `lifecycle.isCurrent` 和 `phase == .refining` 阻擋。
- **剩下的漏洞：** C1 和 C2。
- **缺少 Cmd+C 備援，AC-8 未達成。** 主持端的決定裡沒有包含刪除這項。
- **歷史滿出時會留下孤立的錄音檔。** `addToHistoryVerified` 截斷歷史時，沒有清掉被擠出項目的救援錄音（對比 `addToHistory` 的第 290-295 行）。

## 預設行為

除了 D1，其他行為都與基準相同：

- 片語存放區為空時，`apply` 原樣返回。
- 沒有欄位詞時，請求的設定不變。
- 指令鍵碼為 0 時不會對應任何鍵。
- 歷史 JSON 多了 `isCommand` 欄位，舊版讀取時會忽略它。

## 熱鍵

- **一個鍵只對應一個角色。** `handleFlagsChanged` 依聽寫、翻譯、指令的順序比對，`commandHotkeyDefinition` 遇到衝突就回傳 nil。
- **設定介面的三條路徑都會拒絕衝突。**
- **翻譯鍵的 `didSet` 只檢查聽寫鍵。** 如果其他路徑把翻譯鍵設成指令鍵，指令鍵會被靜默停用。這符合設計的優先順序，但沒有提示使用者。
- **右側 Control 容易誤觸。** 在 toggle 模式下，按 Ctrl 組合鍵也會觸發指令模式。這屬於實機驗證項目。

## 分詞改用 CFStringTokenizer 是否合理

- **換掉分詞器的理由成立。** 有實測證據，放棄 `NLTagger` 和 `NLTokenizer` 是合理的。
- **雜訊詞的問題不能接受，需要修正。**
  - 一段連續 n 個單字詞會產生大約 3n 個片段，例如「的林」「明在」，見 `ContextTerms.swift:152-160`。
  - 排序又是離游標越近越前面，所以靠近游標的雜訊會先佔滿 50 個候選名額，把較遠的真名擠出去。
  - 這些片段也可能讓辨識器偏向錯誤的詞。
- **較簡單的替代做法：**
  - 只保留長度 2 到 4、前後都是多字詞的單字詞連段，或
  - 規定片段的第一個字必須在一份約 100 字的常見姓氏表中。
- 不管採哪一種，都要加一個雜訊數量上限的測試。

## 驗證強度

離線測試抓不到下面三種違規：

| 可能的違規 | 最便宜的檢查方式 |
|---|---|
| 刪掉 `requiresOnDeviceRecognition = true` | 把請求設定抽成純函式，例如 `legacyRequestPlan(fieldTerms:supportsOnDevice:)`，再為它寫測試 |
| 原文少於 12 字時，輸出超過三倍仍放行 | 加一個測試：選取「好」，候選輸出 50 字，預期 `lengthOutOfRange` |
| `HotkeyManager` 對翻譯或重試傳錯旗標，或沒有清除詞表 | 目前完全沒有測試替身，AC-5 要求的「讀取計數」沒有驗證 |

## 精簡建議

- **合併歷史寫入：** 讓 `addToHistory` 在主執行緒時回傳 `saveHistory()` 的結果，就能刪掉 `addToHistoryVerified`。這同時修正錄音檔孤立的問題。
- **減少一層包裝：** `commandDefinition` 和 `sanitizedCommandKeyCode` 只是包一層 `optionalDefinition`，可以直接呼叫。
- **失敗的改寫不必寫入歷史：** `failCommand` 為每次失敗建立空白項目，而且會標成「指令模式原文」，但其實沒有原文可以還原。只用 `showError` 就夠了。
- **提示詞分層：** 固定的英文提示放進 `LanguageModelSession(instructions:)`，使用者資料放在 prompt 裡。這比放在同一個字串中分段更能對抗提示注入。

## 符合性

- **符合專案限制：** 沒有新增網路路徑（現代路徑的資產下載是既有行為），模型提示詞是英文，介面文字是繁體中文，日誌沒有使用者文字。
- **有一處超出設計的收窄：** 翻譯快捷鍵也不讀取前文（`isDictationRole`）。這是比較安全的方向，但沒有記錄。

## 風險：mid

- **可能的損害：**
  - 開啟 B 時，舊版路徑的聽寫可能失敗（B2）。
  - 欄位詞可能進入程式沒有證明是本機的請求（B1）。機率低，但它正是這次隱私邊界的核心承諾。
  - 指令模式在少數情況下，可能貼到錯的欄位或貼上過長的內容。原文都可以從歷史取回。
  - 預設路徑在開始錄音時可能被延遲（D1）。
- **還不確定的部分：** SpeechAnalyzer 實際是否完全在本機執行、各 App 的 AX 實作，以及右側 Control 的衝突程度。

## 我建議的下一步

1. 修正 B1、B2、C1、C2、D1，並把 C3 交給主持端決定是否接受。
2. 補上上表的三個純函式測試。
3. 請擁有者實機檢查：
   - 斷網並移除語言資產後，開啟 B 聽寫，確認聽寫仍然成功。
   - 執行 V-6 的 `ZQXContextProbe` 標記搜尋。
   - 選取短文字後下達長指令，確認不會貼上。
