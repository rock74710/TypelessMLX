# A-065 本機使用統計（tinykoe 建議⑥）

## 概觀

擁有者回答：Q-064-3（使用統計）先做，Q-064-1（Sparkle＋CI）與 Q-064-2（引擎抽套件）先放著。

目標：在本機記錄每日的聽寫次數與字數，讓使用者回答「我這個月用了幾次？哪天最常用？」，並驗證 A-064 的按壓門檻是否真的減少誤觸。

只存數字。逐字稿、原文、App 名稱一律不存，資料不離開本機。

授權來源：A-065「Q-064-3 先做，其他兩個先放著」。

## 方法

三層，與專案既有的 `RecoveryStore`／`AppState` 分工一致：

1. **純邏輯** `TypelessMLX/WorkflowSupport/UsageStatistics.swift`：`UsageDay`（日期字串、次數、字數、被門檻擋下的短按次數）與 `UsageStatistics`（加總、裁切保留期、產生熱力圖格子）。可離線測試，無檔案與時區副作用——呼叫端傳入當日字串。
2. **儲存** `TypelessMLX/Sources/UsageStore.swift`：讀寫 `~/.local/share/typelessmlx/usage.json`，權限 0600，與 `history.json` 同一個目錄。寫入失敗只記日誌，不影響聽寫。
3. **介面** `SettingsView` 新增「使用統計」區塊：最近 12 週的每日熱力圖、本月次數與字數、開關、清除按鈕。

記錄時機：

- 聽寫成功交付（`completePaste` 取得 `.sent`）時記一次，字數取實際交付的文字長度。
- 按壓短於門檻而被丟棄時（`discardShortPress`）記一次短按。這是驗證 A-064 的那個數字。
- 失敗、取消、從歷史重試、語音指令改寫都不計入次數；改寫不是新的聽寫。

保留 365 天，載入與寫入時各裁切一次。

## 介面

- `UsageStatistics`：`public struct UsageDay: Codable, Equatable`（`day: String`、`dictations: Int`、`characters: Int`、`shortPresses: Int`）；`public struct UsageStatistics: Codable`，方法 `recordDictation(day:characters:)`、`recordShortPress(day:)`、`trimmed(keepingDaysFrom:)`、`total(from:to:)`、`grid(days:endingOn:calendarDays:)`。
- `UsageStore`：`load()`、`recordDictation(characters:)`、`recordShortPress()`、`clear()`、`statistics`。
- `AppState`：`@AppStorage("collectUsageStatistics") var collectUsageStatistics: Bool = true`、`lazy var usageStore`。
- 日期字串一律 `yyyy-MM-dd`，使用者所在時區，`Locale(identifier: "en_US_POSIX")`。

## Invariants

- INV-1：統計檔只含日期與整數。任何辨識文字、原文或 App 識別碼都不得寫入。
- INV-2：關閉開關後不再累加任何數字；已存在的資料保留，直到使用者按清除。
- INV-3：統計寫入失敗不得影響聽寫或貼上——記錄只在交付完成之後發生。
- INV-4：同一天多次記錄合併為一筆，不產生重複日期。

## Acceptance criteria

- AC-1：`recordDictation(day:characters:)` 對同一天呼叫三次，得到一筆 `dictations == 3`、字數為三次總和。
- AC-2：`trimmed(keepingDaysFrom:)` 移除早於界線的日期，保留界線當天。
- AC-3：`grid(days:endingOn:calendarDays:)` 回傳的格子數等於要求天數，缺少資料的日期為 0，順序由舊到新。
- AC-4：`total(from:to:)` 只加總區間內的日期。
- AC-5：開關關閉時 `UsageStore.recordDictation` 不改動檔案。
- AC-6：編碼後的 JSON 只有 `day`、`dictations`、`characters`、`shortPresses` 四個鍵。

## Validation

- 離線：`./scripts/test-upgrade.sh`。新測試加入 `TypelessCoreAIWorkflowTests`，不新增 target。
- 需擁有者實機驗證：
  - V-1：實際聽寫數次後，偏好設定的熱力圖顯示當天的次數。
  - V-2：關閉開關後再聽寫，數字不再增加；按清除後歸零。
  - V-3：按住模式輕碰快捷鍵數次，短按次數增加（同時驗證 A-064 的 V-1）。

## Minimality check

- 需求都有對應？是：次數與字數→`UsageDay`；「哪天最常用」→熱力圖；「誤觸是否減少」→`shortPresses`。
- 更簡單的做法？可以直接從既有的 `history.json` 統計，但歷史只留 50 筆（`maxHistoryCount`），回答不了「這個月」。也可以只存次數不存短按，但那樣就驗證不了 A-064，而短按只是一個整數。
- 超出授權的東西？沒有。圖表只用 SwiftUI 既有元件，不引入套件；不做匯出、不做跨裝置同步。
