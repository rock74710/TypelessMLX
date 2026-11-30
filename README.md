# TypelessCoreAI

TypelessCoreAI 是 macOS 選單列語音聽寫 App。按下快捷鍵開始錄音。停止錄音後，App 會把辨識結果貼到游標位置。

## 辨識引擎

| 引擎 | 需求 |
| --- | --- |
| macOS 原生語音辨識（預設） | macOS 13 以上。macOS 26 以上在語系與系統語音資源可用時會優先使用新 Speech API。 |
| Breeze-ASR-25 Core AI | Apple Silicon、macOS 27 以上及本機模型檔。支援中文，單段錄音最多 30 秒。 |

App 的建置與聽寫不需要 Python。Breeze-ASR-25 Core AI 的模型匯出流程使用 Python。

## 開始使用

1. 從 [Releases](../../releases) 下載 TypelessCoreAI 的 DMG。
2. 將 App 拖到「應用程式」。
3. 啟動 App。依提示授權麥克風、語音辨識、輔助使用和輸入監控。
4. 在要輸入文字的欄位點一下。
5. 按右 Option 開始錄音。再按一次右 Option 停止錄音。

可在「偏好設定 → 一般」更改快捷鍵、切換按住模式或關閉浮動指示器。按 Esc 可取消目前工作。辨識後可使用自訂錯詞對照、過濾猶豫詞或啟用 Apple Intelligence 標點整理。聽寫結果可從歷史記錄複製。

### 啟用 Breeze-ASR-25 Core AI

開啟「偏好設定 → 模型」。選擇 **Breeze-ASR-25 Core AI**。按「下載模型」。App 會從 Hugging Face 下載約 2.9 GiB 的模型和 tokenizer，驗證後自動安裝。看到「模型已就緒」後即可使用。

App 優先使用本機的鍵值快取模型，其次是原有拆分模型。一般下載流程提供單體模型。

如需自行產生鍵值快取模型，請先透過 App 下載 tokenizer。在已套用 `scripts/coreai/breeze.patch` 的 Core AI helper 原始碼目錄執行下列命令。匯出的資產約佔 3 GiB。首次使用需要額外空間來準備模型。

```sh
uv run --python 3.12 --with torch==2.9.0 models/whisper/export.py --split-breeze --kv-cache \
  --output-dir "$HOME/.local/share/typelessmlx/coreai-prototype"
```

若要試用 GPU 快速模式，在同一命令加上 `--short-window`。App 會將這組模型保持在記憶體內。準備完成後，錄音在 15 秒內會使用 GPU 快速模式。其他錄音會使用 30 秒視窗。請保留一組 30 秒模型供備援。

快速模式的資產另佔約 3 GiB。縮短視窗可能改變部分錄音的轉寫文字。若要停用，將 `Breeze-ASR-25_split_kv_15s_float16` 移出模型目錄，再重啟 App。

已有模型和 tokenizer 的使用者可直接使用原有檔案。舊版模型選擇若已移除，App 會在啟動時改用 macOS 原生語音辨識。[模型下載頁](https://huggingface.co/schsu/breeze-asr-25-coreai-fp16) · [模型匯出流程](docs/explain/2026-11-30-breeze-core-ai-validation.html)

## 從原始碼建置

使用包含 macOS 26 SDK 的 Xcode。打包 Core AI 助手需要 Apple Silicon、macOS 27 與 Xcode 27。

```bash
./scripts/test-upgrade.sh
./build-app.sh
```

App 和 DMG 會產生在 `build/`。使用 `./build-app.sh --install` 安裝到 `/Applications/TypelessCoreAI.app`。可用 `SIGN_IDENTITY` 指定固定的 Apple 簽章身分。臨時驗證可使用 `./build-app.sh --allow-adhoc`。

App 保留既有 bundle ID，以沿用原有偏好設定。從舊版升級時，先結束 TypelessMLX。若曾啟用舊版登入啟動，請關閉舊版的登入項目，再從新 App 設定。日誌位於 `~/Library/Logs/TypelessCoreAI/`。

## 架構與日誌

`HotkeyManager` 接收全域快捷鍵。`AudioRecorder` 將音訊錄成 WAV。`SpeechStreamer` 使用 macOS Speech API。`CoreAITranscriber` 呼叫套件內的 Breeze 助手。`TextPaster` 將結果貼入目標 App。

若重新建置後需要再次核准輔助使用或輸入監控，請使用固定的 Apple 簽章身分，並從相同的 App 安裝路徑啟動。

## 致謝

- [MediaTek Research](https://huggingface.co/MediaTek-Research/Breeze-ASR-25)
- [Apple Core AI Models](https://github.com/apple/coreai-models)
