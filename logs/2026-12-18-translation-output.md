# 2026-12-18 翻譯輸出（日文／英文）與語言切換

## 做了什麼

先提出六種啟用與切換語言的方案（A-050），擁有者選了「選單列快速切換＋指示器顯示」加「第二個熱鍵當翻譯鍵」，並要求讓使用者選 Apple 系統翻譯或 AFM。接著完成實作：新增輸出語言與引擎設定、可選的第二個修飾鍵、翻譯步驟取代譯文的標點整理，以及失敗一律回退原文。

## 變更的檔案

新增 `TypelessMLX/TextSupport/OutputLanguage.swift`、`TranslationEngineChoice.swift`、`TranslationResultValidator.swift`、`TypelessMLX/Sources/TextTranslator.swift`、`TypelessMLX/Tests/Translation/main.swift`。修改 `HotkeyManager.swift`、`AppState.swift`、`StatusBarController.swift`、`SettingsView.swift`、`HotkeySupport/HotkeyDefinition.swift`、`Tests/HotkeySupport/main.swift`、`Package.swift`、`README.md`。

## 問題與決定

查 SDK 介面確認 `TranslationSession(installedSource:target:)` 在 macOS 26 起不需要 SwiftUI view，因此系統翻譯可以直接在既有 async 流程中呼叫；語言包下載仍只能走系統設定，因此改為導向連結。譯文不再送標點整理，因為既有驗證器只接受中文詞序不變的結果。

兩輪獨立審查共十二項發現全部處理。最重要的是按鍵去抖狀態原本由兩個角色共用，按住模式下輕觸另一個修飾鍵會吃掉主鍵的放開事件而卡住錄音；改為每個鍵碼各自記錄。其次是引擎擲出的錯誤被誤報為逾時、session 快取可能被逾時中的請求並行重用、以及驗證器誤殺「Please translate the file for me.」與「謝謝→Thank you very much.」這類正常譯文。

## 待辦

選單列勾選、雙熱鍵實際按鍵、缺語言包行為三項需要擁有者在自己的機器上確認。是否納入 1.4.0 發布、以及未設定翻譯快捷鍵時要不要自動指派預設鍵，都尚未決定。
