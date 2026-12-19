# TypelessCoreAI

TypelessCoreAI 是 macOS 選單列語音聽寫 App。按下快捷鍵開始錄音。停止錄音後，App 會把辨識結果貼到游標位置。

## 辨識引擎

| 引擎 | 需求 |
| --- | --- |
| macOS 原生語音辨識（預設） | macOS 13 以上。macOS 26 以上在語系與系統語音資源可用時會優先使用新 Speech API。 |
| Breeze-ASR-25 Core AI | Apple Silicon、macOS 27 以上及本機模型檔。支援中文。錄音超過 30 秒時會分段辨識。 |
| Cohere Transcribe 2B MLX（8-bit） | Apple Silicon 及本機 Python 環境與權重。輸出經 OpenCC s2tw 轉為繁體中文。 |

App 的建置與原生聽寫不需要 Python。Breeze-ASR-25 Core AI 的模型匯出流程使用 Python。Cohere Transcribe 2B MLX 的聽寫需要 Python。

## 開始使用

1. 從 [Releases](../../releases) 下載 TypelessCoreAI 的 DMG。
2. 將 App 拖到「應用程式」。
3. 啟動 App。依提示授權麥克風、語音辨識、輔助使用和輸入監控。
4. 在要輸入文字的欄位點一下。
5. 按右 Option 開始錄音。再按一次右 Option 停止錄音。

可在「偏好設定 → 一般」更改快捷鍵、切換按住模式或關閉浮動指示器。按 Esc 可取消目前工作。辨識後可使用自訂錯詞對照、過濾猶豫詞或啟用 Apple Intelligence 標點整理。聽寫結果可從歷史記錄複製。

### 啟用 Breeze-ASR-25 Core AI

開啟「偏好設定 → 模型」。選擇 **Breeze-ASR-25 Core AI**。按「下載模型」。App 會從 Hugging Face 下載約 5.8 GiB 的模型和 tokenizer，驗證每個檔案的 SHA-256 後自動安裝。看到「模型已就緒」後即可使用。

下載內容包含兩組鍵值快取拆分模型：15 秒視窗版供 GPU 快速模式使用，30 秒視窗版供長錄音與備援使用。兩組都已取代舊的單體模型，所以新安裝不再下載單體模型。

如需自行匯出模型，請先透過 App 下載 tokenizer。在已套用 `scripts/coreai/breeze.patch` 的 Core AI helper 原始碼目錄執行下列命令。匯出的資產約佔 3 GiB。首次使用需要額外空間來準備模型。

```sh
uv run --python 3.12 --with torch==2.9.0 models/whisper/export.py --split-breeze --kv-cache \
  --output-dir "$HOME/.local/share/typelessmlx/coreai-prototype"
```

自行匯出 GPU 快速模式的模型時，在同一命令加上 `--short-window`。App 會將這組模型保持在記憶體內。準備完成後，錄音在 15 秒內會使用 GPU 快速模式。其他錄音會使用 30 秒視窗模型。錄音超過 30 秒時，helper 會在較安靜的位置切段，再依序合併文字。請保留一組 30 秒模型供長錄音及備援。

快速模式的資產另佔約 3 GiB。縮短視窗可能改變部分錄音的轉寫文字。若要停用，將 `Breeze-ASR-25_split_kv_15s_float16` 移出模型目錄，再重啟 App。

已有模型和 tokenizer 的使用者可直接使用原有檔案。舊版模型選擇若已移除，App 會在啟動時改用 macOS 原生語音辨識。[模型下載頁](https://huggingface.co/schsu/breeze-asr-25-coreai-fp16) · [模型匯出流程](docs/explain/2026-11-30-breeze-core-ai-validation.html)

### Breeze 停頓分段預覽（實驗）

安裝 Breeze 15 秒短音窗模型後，在「偏好設定 → 模型」選擇 Breeze，開啟「Breeze 停頓分段預覽」。預設關閉。暖機期間沿用 Apple 預覽。暖機後每 240 毫秒檢查停頓。停止錄音後，App 仍辨識完整錄音。另開啟「錄音時預先整理首段標點」可讓 AFM 試算前段。[Breeze 速度測試](docs/explain/2026-12-18-breeze-speed.html)

### 啟用 Cohere Transcribe 2B MLX

本 App 使用 [MLX Community 的 8-bit 版本](https://huggingface.co/mlx-community/cohere-transcribe-2.0-8bit/tree/062c60e1cbad7fdb2591235b569fb8ba6b709f8b)。這個版本由 [Cohere 官方 2B 模型](https://huggingface.co/CohereLabs/cohere-transcribe-2.0) 轉換而來。權重約 2.57 GB，可免登入下載。

1. 在 Apple Silicon Mac 上開啟「偏好設定 → 模型」。
2. 選擇 **Cohere Transcribe 2B MLX（8-bit，繁體中文）**。
3. 若模型或執行環境缺漏，按「下載並設定 Cohere 2B」。首次安裝還會下載所需工具、Python 3.12 及 MLX 套件。
4. 待設定頁顯示「本機模型已備妥」後開始聽寫。若下載中斷，可以再次按下載按鈕。

App 在本機辨識，使用 OpenCC s2tw 輸出繁體中文。模型在兩次聽寫之間常駐記憶體。開發者也可以在專案根目錄執行 `./scripts/setup-cohere.sh`。

### Cohere 串流辨識（實驗）

選擇 Cohere 後，可在模型設定開啟「Cohere 串流辨識」。預設關閉。開啟後，Cohere 同時負責預覽和定稿。App 每收集 240 毫秒音訊就排入佇列。推理未完成時，App 會合併後續音訊。預覽更新速度取決於本機效能。

程式會重新辨識尚未確定的片段。偵測到停頓後，程式會保留前段文字。若連續 15 秒沒有合適的切點、音訊長度不符或串流失敗，App 會改用整份錄音。這可能中斷預覽。分段可能改變用字與標點。若要讓 AFM 提前補標點，請另開啟「錄音時預先整理首段標點」。[Cohere 速度測試](docs/explain/2026-12-18-cohere-speed.html)

## 翻譯輸出（日文／英文）

App 可以把聽寫結果翻成日文或英文再貼上。預設關閉。

1. 開啟「偏好設定 → 一般 → 翻譯輸出」。
2. 在「翻譯快捷鍵」選一個與辨識快捷鍵不同的修飾鍵，例如 Right Command。
3. 選「輸出語言」：日文或英文。
4. 選「翻譯引擎」：Apple 系統翻譯或 Apple Intelligence (AFM)。

辨識快捷鍵永遠輸出原文。翻譯快捷鍵輸出所選語言。錄音指示器顯示 `中→日` 或 `中→英`。語言與引擎也可從選單列直接切換。

Apple 系統翻譯需要先在系統設定下載語言包。缺少語言包、翻譯逾時或輸出未通過檢查時，App 會貼上原文並顯示提示。譯文不再送標點整理。自訂詞典與猶豫詞移除在翻譯之前套用。

## 辨識速度

1.1.0 用三項改動把 Breeze Core AI 的辨識時間從約 33 秒降到 1 秒以內：

1. **拆分模型。** 編碼器與解碼器分成兩個 `.aimodel`。解碼每一個字元時重用同一份編碼結果，不再重算。同一段音檔從 79.4 秒降到 7.0 秒。
2. **常駐 GPU helper。** App 啟動時預先載入模型並保持在記憶體內。不再每次辨識都重新載入。
3. **15 秒固定視窗加鍵值快取。** 短錄音走 15 秒視窗的 float16 模型，固定輸入形狀讓 GPU 可以排程，注意力資料也可快取。編碼器要處理的範圍因此縮小一半。

六段測試音檔在 Apple M4 Pro 上的暖機中位數為 0.331 至 0.795 秒，比舊的 MLX 版本快 11.8% 至 45.7%，輸出文字相同。錄音超過 15 秒、helper 未就緒或快速辨識超過 5 秒時，App 會改用 30 秒模型。

[實測數據與方法](docs/explain/2026-11-30-breeze-coreai-faster-than-mlx.html)

## 從原始碼建置

使用包含 macOS 26 SDK 的 Xcode。打包 Core AI 助手需要 Apple Silicon、macOS 27 與 Xcode 27。

```bash
./scripts/test-upgrade.sh
./build-app.sh
```

App 和 DMG 會產生在 `build/`。使用 `./build-app.sh --install` 安裝到 `/Applications/TypelessCoreAI.app`。可用 `SIGN_IDENTITY` 指定固定的 Apple 簽章身分。臨時驗證可使用 `./build-app.sh --allow-adhoc`。

發布用的建置使用 `./build-app.sh --notarize`。此選項要求 Developer ID Application 簽章身分，加上強化執行階段與安全時間戳記，然後把 App 與 DMG 送交 Apple 公證並蓋上票證。先建立一次 notarytool 認證：

```bash
xcrun notarytool store-credentials TypelessCoreAI \
  --apple-id <apple-id> --team-id <TEAMID> --password <app-specific-password>
```

認證名稱可用 `NOTARY_PROFILE` 更改。

App 保留既有 bundle ID，以沿用原有偏好設定。從舊版升級時，先結束 TypelessMLX。若曾啟用舊版登入啟動，請關閉舊版的登入項目，再從新 App 設定。日誌位於 `~/Library/Logs/TypelessCoreAI/`。

## 架構與日誌

`HotkeyManager` 接收全域快捷鍵。`AudioRecorder` 將音訊錄成 WAV。`SpeechStreamer` 使用 macOS Speech API。`CoreAITranscriber` 呼叫套件內的 Breeze 助手。`TextPaster` 將結果貼入目標 App。

若重新建置後需要再次核准輔助使用或輸入監控，請使用固定的 Apple 簽章身分，並從相同的 App 安裝路徑啟動。

## 致謝

- [MediaTek Research](https://huggingface.co/MediaTek-Research/Breeze-ASR-25)
- [Apple Core AI Models](https://github.com/apple/coreai-models)
