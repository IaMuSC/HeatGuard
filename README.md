# 合蓋不睡（HeatGuard）

繁體中文 | [English](#english)

合蓋不睡是 macOS 13 以上版本的選單列 app。它可以在使用者明確開啟後停用系統睡眠，並監看 CPU、可取得的溫度、熱狀態與電池；到達安全截止條件時，會在本程式擁有該設定的前提下嘗試恢復睡眠。

## 運作方式

- 開啟時，macOS 會要求管理員授權執行全系統的 `pmset -a disablesleep 1`。一般 IOPM idle-sleep assertion 不會阻止合蓋睡眠；閉蓋顯示模式通常還要求外接顯示器、電源與外接輸入裝置。此 app 使用系統層級設定，能否符合特定 Mac 的實際合蓋需求仍應由使用者自行確認。
- app 會在 `~/Library/Application Support/HeatGuard/state.json` 記下自己開啟設定的 PID 與時間。它只會在擁有標記時自動還原；若設定原本由其他程式開啟，狀態會標示為「由其他來源設定」，安全截止不會擅自關閉它。選單仍提供手動關閉。
- 正常結束、登出、關機或收到終止訊號時，app 會嘗試還原自己擁有的設定。若免密碼規則不可用，會要求管理員授權；還原失敗時保留標記並顯示警告。若程序異常結束，下一次啟動會詢問要還原，或保持開啟並接手管理。
- 取樣間隔為 30 秒，只有 `SleepDisabled` 開啟時才讀取硬體資料。CPU 使用率由 macOS `host_statistics` 取得；電源來源與電池由 IOKit IOPS 取得；熱狀態採用 `ProcessInfo.thermalState`。
- 溫度為選用資料來源：只在 Apple Silicon 且 app bundle 有可執行的 `macmon` 時讀取；Intel 或感測器不可用時會顯示「無法取得」，不會把缺值當作 0°C。

## 安全截止預設值

| 項目 | 預設值 | 行為 |
| --- | ---: | --- |
| CPU 黃色警示 | 75% | 連續 3 次取樣超標時警示 |
| CPU 自動關閉 | 85% | 連續 3 次取樣超標時恢復睡眠 |
| 溫度黃色警示 | 65°C | 連續 3 次取樣超標時警示；無感測值時略過 |
| 溫度自動關閉 | 80°C | 連續 3 次取樣超標時恢復睡眠；無感測值時略過 |
| 系統熱狀態 | serious / critical | 立即嘗試恢復睡眠 |
| 電池截止 | 電池 20% 以下 | 預設啟用，只在使用電池時生效 |
| 拔除電源截止 | 關閉 | 可在設定中啟用 |
| 自動關閉計時器 | 2 小時 | 選單可設 Off、15 分鐘、30 分鐘、1、2、4 或 8 小時 |

CPU 與溫度警示無法保證預測硬體溫度或避免損壞。合蓋放入包袋前請先關閉睡眠停用並確認 Mac 已睡眠；持續運作可能造成過熱與電池耗盡。自動截止無法代替實際監看。

## 安裝 ZIP 或 DMG

1. 從下載的 DMG 開啟 `HeatGuard.app`，將 app 拖到 `Applications`；ZIP 則解壓縮後將 app 拖到 `Applications`。
2. 第一次開啟若顯示「無法確認開發者」，在 Finder 對 app 按右鍵並選「打開」，再確認一次。若 macOS 仍封鎖，前往「系統設定」→「隱私權與安全性」→「仍要打開」。
3. 也可在確認來源可信後，於終端機移除隔離標記：`xattr -dr com.apple.quarantine /Applications/HeatGuard.app`。
4. 在選單列按「開啟合蓋不睡」並完成管理員授權。安裝免密碼自動關閉規則是選用步驟，只有使用者點選並確認後才會執行。

目前預設是 ad-hoc 簽章，未公證；Gatekeeper 提示是預期行為。正式 Developer ID 簽章與 Apple 公證需由發行者自行設定。

## 從原始碼建置

需要 Xcode Command Line Tools、Swift、`lipo`、`codesign`、`python3` 與 macOS SDK；不需要 Xcode 專案或網路依賴。

```sh
./tests/run-tests.sh
./build.sh
./release.sh
```

`build.sh` 建置 arm64 與 x86_64 的 macOS 13 universal binary，使用 ad-hoc 簽章，輸出到 `build/v<version>-<timestamp>/HeatGuard.app`；每次建置使用新目錄以保留既有產物。`macmon` 為選用項目；若本機找到 arm64 版本，才會放入 app。也可執行 `python3 scripts/make-icon.py` 重建 app icon。`release.sh` 會封裝最新的成功建置，產生 ZIP、DMG 與 SHA-256 清單；設定 `SIGN_IDENTITY` 可做 Developer ID 簽章，設定 `NOTARY_PROFILE` 可提交公證。兩者需有發行者自己的憑證與 notarytool 設定。

### 效能測量

`scripts/measure-memory.sh <app 路徑> <秒數>` 會把 app 複製到 `measure/` 下的暫存目錄再啟動，量測 `ps` 的 RSS、`footprint` 的實體記憶體與峰值、CPU 時間與啟動時間；不會結束或取代已安裝在 `~/Applications` 的 app。`scripts/launch-time.swift` 用 LaunchServices 的完成回呼量測啟動時間，`scripts/ab-cpu.sh` 與 `scripts/trace-children.sh` 用來比較兩個版本的 CPU 與子程序數量。除錯時可在 app 的環境變數設定 `HG_TRACE_CHILDREN=1`，讓 `ProcessRunner` 把每次呼叫子程序的指令與耗時寫到 stderr；`HG_STARTUP_METRICS=1` 則印出啟動到選單就緒的時間。

## 贊助

HeatGuard 維持免費，全部功能都不需要付費；贊助純屬自願，不會解鎖任何東西。選單列的「贊助」項目與關於視窗中的按鈕會用預設瀏覽器開啟贊助連結。

連結來源是 app bundle 內 `Info.plist` 的 `HGSponsorURL`（可另用 `HGSponsorAlternateURL` 放第二個，例如「定期贊助」）。目前兩個值都還是 `SPONSOR_URL_TBD` 佔位值：只要值為空、缺失或仍是佔位值，選單項目與按鈕就會隱藏；只有 `http`/`https` 網址會被開啟。`Mu` 尚未選擇平台，請勿自行填入未確認的帳號網址。

選擇平台後需要改動兩處，讓它們保持一致：

1. `Info.plist`：把 `HGSponsorURL`（與需要時的 `HGSponsorAlternateURL`）換成真實的 `https://` 網址。
2. `.github/FUNDING.yml`：取消註解對應的平台項目並填上帳號。

## 常見問題

**為什麼要管理員密碼？** `pmset` 修改系統層級的睡眠行為需要管理員權限。HeatGuard 不會在安裝或啟動時自動停用睡眠。

**安全截止為什麼可能無法恢復睡眠？** 自動關閉先使用 `sudo -n`，不會在無人操作時跳出密碼視窗。可選擇從選單安裝僅允許 `pmset -a disablesleep 0` 的免密碼規則；若未安裝或規則失效，app 會大聲警告並每 30 秒重試。

**為什麼溫度顯示無法取得？** 溫度需要 Apple Silicon 與可執行的 `macmon`；CPU、電池與熱狀態仍會使用原生資料來源。

**如何移除？** 先在選單關閉合蓋不睡，並取消登入時自動啟動，再將 `HeatGuard.app` 移到垃圾桶。若曾自行安裝選用的 sudoers 規則，請以管理員方式移除 `/etc/sudoers.d/heatguard-off`；移除 app 不會自動刪除該系統規則。

## 參考資料

- [Apple IOPM idle-sleep assertion 說明](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep)
- [Apple 閉蓋連接外接顯示器說明](https://support.apple.com/en-us/102501)
- [Apple 開源 pmset 手冊](https://github.com/apple-oss-distributions/PowerManagement/blob/main/pmset/pmset.1)
- [Apple SMAppService 文件](https://developer.apple.com/documentation/servicemanagement/smappservice)
- [macmon 專案與 MIT 授權](https://github.com/vladkens/macmon)

---

<a id="english"></a>

# English

HeatGuard is a macOS 13+ menu-bar app. After the user explicitly enables it, the app disables system sleep and monitors CPU, available temperature, thermal state, and battery. When a safety limit is reached, it tries to restore sleep only when HeatGuard owns the setting.

## How it works

- Enabling asks for administrator authorization to run the system-wide `pmset -a disablesleep 1` command. A normal IOPM idle-sleep assertion does not prevent lid-close sleep; closed-display mode generally also requires an external display, power, and external input devices. This app uses a system-level setting. Verify the behavior on the Mac you intend to use.
- HeatGuard records its PID and timestamp in `~/Library/Application Support/HeatGuard/state.json` after taking ownership. It automatically restores sleep only when that ownership marker belongs to the current process. If another program enabled the setting, the app reports that and leaves automatic cutoffs unable to change it; a manual restore remains available.
- On normal quit, logout, shutdown, or termination signals, HeatGuard tries to restore sleep it owns. It requests administrator authorization if the passwordless rule is unavailable. If restoration fails, it keeps the marker and warns. After an abnormal exit, the next launch asks whether to restore sleep or keep it enabled and adopt ownership.
- Sampling runs every 30 seconds and reads hardware only while `SleepDisabled` is on. CPU usage comes from macOS `host_statistics`; battery and power-source data come from IOKit IOPS; thermal state comes from `ProcessInfo.thermalState`.
- Temperature is optional: it is read only on Apple Silicon when an executable `macmon` is bundled. Intel Macs and unavailable sensors show “Unavailable”; missing data is never treated as 0°C.

## Default safety cutoffs

| Item | Default | Behavior |
| --- | ---: | --- |
| CPU warning | 75% | Warn after 3 consecutive samples |
| CPU cutoff | 85% | Restore sleep after 3 consecutive samples |
| Temperature warning | 65°C | Warn after 3 consecutive samples; skipped when unavailable |
| Temperature cutoff | 80°C | Restore sleep after 3 consecutive samples; skipped when unavailable |
| System thermal state | serious / critical | Immediately try to restore sleep |
| Battery cutoff | 20% or less | Enabled by default, only on battery |
| Unplugged cutoff | Off | Optional setting |
| Auto-off timer | 2 hours | Off, 15/30 minutes, or 1/2/4/8 hours |

These cutoffs cannot predict hardware temperature or guarantee protection. Disable sleep prevention and confirm the Mac is asleep before placing a closed Mac in a bag. Continued operation can cause heat and battery drain; automatic cutoffs do not replace monitoring.

## Install from ZIP or DMG

1. Open the DMG and drag `HeatGuard.app` to `Applications`; or unzip the ZIP and drag the app to `Applications`.
2. If Gatekeeper says the developer cannot be verified, right-click the app in Finder and choose **Open**, then confirm. If macOS still blocks it, use **System Settings → Privacy & Security → Open Anyway**.
3. After verifying the source, you can also remove quarantine in Terminal: `xattr -dr com.apple.quarantine /Applications/HeatGuard.app`.
4. Choose **Enable lid-close sleep prevention** from the menu bar and authorize the administrator prompt. Installing the optional passwordless rule is separate and only runs after the user clicks and confirms it.

The default build is ad-hoc signed and not notarized, so a Gatekeeper warning is expected. Developer ID signing and Apple notarization must be configured by the publisher.

## Build from source

Requires Xcode Command Line Tools, Swift, `lipo`, `codesign`, `python3`, and the macOS SDK. No Xcode project or network dependencies are used.

```sh
./tests/run-tests.sh
./build.sh
./release.sh
```

`build.sh` builds an arm64 and x86_64 universal binary for macOS 13 and ad-hoc signs it to a new `build/v1.0.0-<timestamp>/HeatGuard.app` directory, preserving prior outputs. `macmon` is optional and bundled only when an arm64 binary is available. Run `python3 scripts/make-icon.py` to regenerate the app icon. `release.sh` packages the latest successful build and creates a ZIP, DMG, and SHA-256 list. `SIGN_IDENTITY` enables Developer ID signing; `NOTARY_PROFILE` submits the DMG with `notarytool`. Both require the publisher’s own credentials and profile.

## Sponsors

HeatGuard stays free and no feature is gated: sponsoring is entirely optional and unlocks nothing. The "Sponsor" status-menu item and the button in the About window open a sponsor page in the default browser.

The destination comes from the app bundle's Info.plist key `HGSponsorURL` (`HGSponsorAlternateURL` optionally holds a second destination, for example recurring support). Both values are currently the placeholder `SPONSOR_URL_TBD`, so both entries stay hidden today. A missing, empty, or placeholder value hides the entry, and only `http`/`https` URLs can ever be opened.

Once a platform is chosen, update both places so they stay consistent:

1. `Info.plist`: replace `HGSponsorURL` (and `HGSponsorAlternateURL` when used) with a real `https://` URL.
2. `.github/FUNDING.yml`: uncomment the matching platform entry and fill in the account.

## FAQ

**Why does it need administrator authorization?** Changing system-wide sleep behavior with `pmset` requires administrator rights. HeatGuard does not disable sleep during installation or launch.

**Why might a safety cutoff fail to restore sleep?** Automatic shutdown first uses `sudo -n`, so it will not open a password prompt unattended. The optional menu item installs a rule limited to `pmset -a disablesleep 0`. If the rule is missing or fails, HeatGuard warns loudly and retries every 30 seconds.

**Why is temperature unavailable?** Temperature requires Apple Silicon and an executable `macmon`. CPU, battery, and thermal-state readings still use native sources.

**How do I uninstall?** Turn off sleep prevention, disable launch at login, then move `HeatGuard.app` to Trash. If you installed the optional sudoers rule, remove `/etc/sudoers.d/heatguard-off` as an administrator; deleting the app does not remove that system rule.

## References

- [Apple IOPM idle-sleep assertion](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep)
- [Apple closed-display guidance](https://support.apple.com/en-us/102501)
- [Apple open-source pmset manual](https://github.com/apple-oss-distributions/PowerManagement/blob/main/pmset/pmset.1)
- [Apple SMAppService documentation](https://developer.apple.com/documentation/servicemanagement/smappservice)
- [macmon project and MIT license](https://github.com/vladkens/macmon)
