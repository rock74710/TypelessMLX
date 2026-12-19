## TypelessCoreAI 1.4.1 · Build 10

簽章維護版。功能與 1.4.0 完全相同，沒有新增或修改任何行為。

### 這版改了什麼

- **強化執行階段（hardened runtime）。** App 與套件內的 Breeze 助手都以強化執行階段簽署，並加上安全時間戳記。這是 Apple 對分發軟體的現行要求，也是日後申請公證的前提。
- **DMG 本身也已簽署。** 之前只有 App 有簽章，磁碟映像沒有。現在兩者都是 Developer ID 簽章。
- **建置腳本新增 `--notarize`。** 供日後申請 Apple 公證使用；這一版尚未公證。

升級不需要任何設定變更。偏好設定、自訂詞典與快捷鍵都會沿用。

### 安裝與相容性

1. 下載 `TypelessCoreAI-1.4.1.dmg`。可用同頁的 `.sha256` 檔核對下載內容。
2. 結束舊版，再將 App 拖入「應用程式」。
3. 首次使用時，依系統提示授予必要的權限。

因為簽章變了，macOS 可能要求重新授權「輔助使用」與「輸入監控」。請在「系統設定 → 隱私權與安全性」確認兩項都已勾選 TypelessCoreAI。

App 需要 macOS 13 或更新版本。翻譯輸出需要 macOS 26 或更新版本：系統翻譯需要已安裝的語言包，AFM 需要 Apple Intelligence 可用。Cohere 需要 Apple Silicon。Breeze Core AI 需要 Apple Silicon 和 macOS 27 或更新版本。

App 已使用 Developer ID 簽署，未經 Apple 公證。首次啟動時 macOS 會顯示無法驗證開發者：請在 Finder 對 App 按右鍵選「打開」，或到「系統設定 → 隱私權與安全性」按「仍要打開」。
