# 2026-11-30 發布 TypelessCoreAI 1.1.0 到 GitHub

## 做了什麼

把目前核可的版本發布到 rock74710/TypelessCoreAI。main 新增一個 squash commit `d0f71e6`，
建立並推送 v1.1.0 標籤，重建 DMG 並替換原草稿 Release 的舊資產，然後發布為 Latest。
另外把提速的原因寫進 README 與 Release 說明。

## 檔案變動

公開 repo：9 個原始碼與腳本檔更新、README 新增「辨識速度」章節、新增 2 份 explain 文件。
本機：提交先前未提交的 LINE 貼上修正與工作流程設定，README 同步，`.agentflow/devlog.md` 記錄 A-026。
新增 `logs/2026-11-30-github-release-1.1.0.md`。

## 問題與決定

草稿 Release 的 DMG 是清晨 03:13 的舊版，不含提速與 LINE 修正，必須重建。
遠端 main 與本機歷史沒有共同祖先；依擁有者選擇只累加 squash commit，不 force push。
DMG 不做 Apple 公證，Release 說明改為寫明按住 Control 開啟的繞過步驟。
`gh release edit --draft=false` 需要實際存在的標籤，因此先推 v1.1.0 標籤再發布。
建置會在 `build/` 重新產生相同 Bundle ID 的 App 複本，會讓輔助使用授權失效，已於建置後移除。

## 待辦

本機 origin 仍指向舊的 TypelessMLX repo，落後 31 個 commit 未推送（Q-026-1）。
`build-app.sh` 尚未自動清理 `build/` 的 App 複本（Q-026-2）。
