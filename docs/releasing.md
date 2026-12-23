# 發行流程

每個版本依序完成以下步驟。任何一步失敗就停下來修正，不要跳過。

## 1. 準備

- 更新 `Info.plist` 的 `CFBundleShortVersionString`（版本）與 `CFBundleVersion`（建置號）。
- 在 `CHANGELOG.md` 加上新版本的條目，說明使用者可見的變更。
- 確認 `git status` 乾淨，或只包含這次發行的改動。

## 2. 自動檢查

```bash
./Tests/run-tests.sh      # 自我測試，必須輸出 SELFTEST PASS
./build.sh                # 建置 universal app
```

CI（`.github/workflows/test.yml`）會在推送時自動跑自我測試。

## 3. 實機測試

複製 `docs/release-test-log.md` 為 `docs/test-logs/<版本>.md`，在至少一台 Apple Silicon Mac 與一台 Intel Mac（若可取得）上逐項勾選。失敗項目必須修正或明確記錄為已知問題，才能發行。

## 4. 打包

```bash
./release.sh              # 產生 dist/HeatGuard-<版本>.zip 與 .dmg
```

`release.sh` 會更新 `dist/SHA256SUMS.txt`。發行前可自行核對：

```bash
cd dist && shasum -a 256 -c SHA256SUMS.txt
```

## 5. 標記與發行

```bash
git tag v<版本>
git push origin v<版本>
gh release create v<版本> dist/HeatGuard-<版本>.zip dist/HeatGuard-<版本>.dmg dist/SHA256SUMS.txt \
  --title "HeatGuard <版本>" --notes-file docs/RELEASE-NOTES-<版本>.md
```

發行說明寫給使用者看：列出變更、已知問題、以及「未經過 Apple 公證，首次開啟需手動允許」的提醒。

## 6. 發行後

- 確認下載連結可用，並用 `shasum -a 256` 核對 zip 的雜湊與 `SHA256SUMS.txt` 一致。
- 若發現嚴重問題，撤回該 release 並在 CHANGELOG 說明，不要覆寫同一版本的檔案。

## 注意

- 不要在 repo 中提交 `build/`、`dist.partial-*` 等暫存輸出（已在 `.gitignore` 中忽略的除外）。
- 公開 repo 之前，先確認 `SECURITY.md` 的私密通報功能已在 GitHub 設定中開啟。
