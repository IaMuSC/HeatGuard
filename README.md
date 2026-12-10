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

## 自動開啟與關閉（指定程式執行時）

在「設定…」中勾選要監看的項目。任一項目執行中時，合蓋不睡會自動開啟；全部結束並超過寬限期（預設 2 分鐘，可選 1、2、5、10 分鐘）後自動關閉。只有 HeatGuard 自己開啟的工作階段會被自動關閉；手動開關會把控制權交還給使用者。安全截止永遠優先。

| 類別 | 項目 | 偵測方式 |
| --- | --- | --- |
| AI 命令列工具（預設勾選） | claude、codex、gemini、aider、cursor-agent、ollama | 每 20 秒讀取一次程序清單（`ps`），比對執行檔名稱，以及 `node`／`bun`／`python` 所啟動的腳本名稱 |
| GUI App（預設勾選） | Cursor、Antigravity、Windsurf | NSWorkspace 的啟動／結束通知，不做輪詢 |
| VS Code（預設不勾選） | `com.microsoft.VSCode` | 同上 |
| 自訂 | 逗號分隔；`app:名稱` 指 GUI App，其餘為命令列程序名稱 | 依上述方式 |

- 自動開啟是無人操作情境，**不會要求 Touch ID**（指紋需要人在機器前）。它會先嘗試免密碼規則，沒有規則時才使用一般的管理員授權對話框。同一次程式執行中只詢問一次，取消後要等程式重新開始才會再問。
- 嚴重熱狀態，或拔除電源／低電量截止會立即觸發時，不會自動開啟，並會通知原因。
- 自動關閉不會跳出密碼視窗（與安全截止相同），需要已安裝的免密碼規則；沒有規則時會顯示警告並於之後的取樣重試。
- 命令列工具以程序名稱比對。若某工具的執行檔名稱與上表不同（例如以版本號當名稱），請在自訂欄位加入實際名稱。各工具的實際程序名稱尚未在本機逐一實測。
- 通知：自動開啟、自動關閉、安全截止與計時結束都會說明原因，可在設定中關閉；錯誤與警告仍會顯示。
- 關閉「指定程式執行時自動開啟」後，目前的工作階段不會再被自動關閉。

## 安裝 ZIP 或 DMG

1. 從下載的 DMG 開啟 `HeatGuard.app`，將 app 拖到 `Applications`；ZIP 則解壓縮後將 app 拖到 `Applications`。
2. 第一次開啟若顯示「無法確認開發者」，在 Finder 對 app 按右鍵並選「打開」，再確認一次。若 macOS 仍封鎖，前往「系統設定」→「隱私權與安全性」→「仍要打開」。
3. 也可在確認來源可信後，於終端機移除隔離標記：`xattr -dr com.apple.quarantine /Applications/HeatGuard.app`。
4. 在選單列按「開啟合蓋不睡」並完成 Touch ID 或管理員授權。安裝免密碼規則是選用步驟，只有使用者點選並確認後才會執行；若你裝的是 1.1.1 的舊規則（只允許關閉），請在選單選「升級免密碼權限（加入開啟）…」，之後開啟就只需要 Touch ID。

目前預設是 ad-hoc 簽章，未公證；Gatekeeper 提示是預期行為。正式 Developer ID 簽章與 Apple 公證需由發行者自行設定。

### Homebrew（自架 tap，尚未建立）

```bash
brew install --cask IaMuSC/tap/heatguard
```

此指令需要先建立 tap 倉庫 `IaMuSC/homebrew-tap`，並放入 `Casks/heatguard.rb`（本專案的 `Casks/heatguard.rb` 是範本；`release.sh` 會另外產生已填入 SHA-256 的 `dist/heatguard.rb`）。官方 homebrew-cask 不接受未公證、ad-hoc 簽章的 app，所以這個安裝方式只適用於自架 tap。tap 建立前請使用 ZIP 或 DMG。

## 免密碼規則與 Touch ID

`pmset` 需要 root。為了讓「關閉」不需要密碼，以及讓「開啟」只需要指紋，HeatGuard 可以安裝一條 sudoers 規則。**這個步驟是可選的，只有你在設定或選單裡點選並確認後才會安裝。**

### 規則內容

檔案位置 `/etc/sudoers.d/heat-guard-off`，內容只有一行（名稱請換成你的登入帳號）：

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

- 只允許這兩個**完整命令**（開啟與關閉），沒有任何萬用字元。
- 參考檔案格式、檔名與權限：安裝時以 `root:wheel`、`0440` 寫入，並用 `visudo -c` 驗證語法後才啟用；驗證失敗不會覆蓋原檔。
- 取得的權限僅限「開啟／關閉合蓋不睡」，不含其他 root 能力，也不能執行其他 pmset 參數。

### 三種狀態

app 每次啟動都會以 `sudo -n -l` 檢查這兩條命令（只檢查、不執行）：

| 狀態 | 意義 | app 行為 |
| --- | --- | --- |
| 未安裝 | 兩條都不允許 | 開啟用 Touch ID 後退回管理員對話框；關閉也退回管理員對話框 |
| 只允許關閉（1.1.1 舊規則） | 只有 `disablesleep 0` 被允許 | 選單出現「升級免密碼權限（加入開啟）…」，設定頁也會提示可升級 |
| 開啟＋關閉 | 兩條都允許 | 關閉免密碼；開啟只需 Touch ID（或裝置密碼） |

### 如何安裝與升級

1. 選單列 →「安裝免密碼權限…」（或已經是舊規則時的「升級免密碼權限（加入開啟）…」，設定頁也有一樣按鈕）。
2. 對話框會顯示即將寫入的規則全文與路徑，確認後 macOS 會要求**一次**管理員授權——這個授權由你本人在眼前點選。
3. 升級同樣只蓋寫同一個檔案 `/etc/sudoers.d/heat-guard-off`，不需要先手動刪除。

### 安全性與解除安裝

- 規則不會在安裝 app、啟動 app 或首次開啟時自動寫入。
- 解除安裝請自行在終端機執行：`sudo rm /etc/sudoers.d/heat-guard-off`（app 不會自動移除系統規則）。
- 若 `sudo -n` 被拒絕或規則消失，所有操作都會退回原本的管理員密碼對話框，功能不會壞掉。

### 自動開啟不使用 Touch ID

指定的程式或 AI 工具啟動時，電腦可能是無人看管的，指紋不可能由機器給出，所以自動開啟**永遠不會要求 Touch ID**：它先試免密碼規則，規則不存在或 `sudo -n` 失敗時，退回一般管理員對話框（整個 app 生命週期內只問一次，取消後要等程式重新開始才會再問）。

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

HeatGuard 維持免費，全部功能都不需要付費；贊助純屬自願，不會解鎖任何東西。選單列的「贊助」項目與關於視窗中的按鈕會用預設瀏覽器開啟贊助頁面，分兩個入口：

- **Ko-fi**（國際）：Info.plist 的 `HGSponsorURLKofi`
- **歐付寶**（台灣實況主收款頁）：Info.plist 的 `HGSponsorURLLocal`

目前兩個值都還是 `SPONSOR_URL_TBD` 佔位值，因此兩個項目都隱藏。值為空或仍是佔位值時會隱藏；只有 `http`/`https` 網址會被開啟。舊版的 `HGSponsorURL`／`HGSponsorAlternateURL` 只在新的鍵完全不存在時作為備援。尚未選定帳號時，請勿自行填入未確認的網址。

選擇帳號後需要改動兩處，讓它們保持一致：

1. `Info.plist`：把 `HGSponsorURLKofi`／`HGSponsorURLLocal` 換成真實的 `https://` 網址。
2. `.github/FUNDING.yml`：Ko-fi 取消註解 `ko_fi:` 並填入帳號；歐付寶沒有內建的 FUNDING 欄位，可放在 `custom:`。

## 常見問題

**為什麼要管理員密碼？** `pmset` 修改系統層級的睡眠行為需要管理員權限。HeatGuard 不會在安裝或啟動時自動停用睡眠。

**安全截止為什麼可能無法恢復睡眠？** 自動關閉先使用 `sudo -n`，不會在無人操作時跳出密碼視窗。可選擇從選單安裝免密碼規則（見「免密碼規則與 Touch ID」）；若未安裝或規則失效，app 會大聲警告並每 30 秒重試。

**為什麼溫度顯示無法取得？** 溫度需要 Apple Silicon 與可執行的 `macmon`；CPU、電池與熱狀態仍會使用原生資料來源。

**如何移除？** 先在選單關閉合蓋不睡，並取消登入時自動啟動，再將 `HeatGuard.app` 移到垃圾桶。若曾自行安裝選用的 sudoers 規則，請自行在終端機執行 `sudo rm /etc/sudoers.d/heat-guard-off`；移除 app 不會自動刪除該系統規則。

**能用 Touch ID 授權嗎？** 可以，但要先安裝免密碼規則（見「免密碼規則與 Touch ID」）。1.1.2 起，手動開啟的流程改為「LocalAuthentication 指紋／裝置密碼檢查 → `sudo -n /usr/bin/pmset -a disablesleep 1`」，所以指紋就能開啟，不再需要打管理員密碼。手動關閉不會詢問。沒有規則或 `sudo -n` 被拒絕時，仍會退回原本的 macOS 管理員對話框（`osascript … with administrator privileges`）；該對話框沒有指紋按鈕，這是 macOS 的限制。若想讓終端機的 `sudo` 也使用 Touch ID，可在 macOS 14 以上由使用者自行於 `/etc/pam.d/sudo_local` 加入 `auth       sufficient     pam_tid.so`；這會修改系統設定、需要管理員權限，刪除該行即可還原。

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

## Automatic on/off for watched apps and tools

Select items in **Settings…**. While any selected app or tool is running, HeatGuard turns on automatically. After all of them have exited for the grace period (2 minutes by default; 1, 2, 5, or 10 minutes can be chosen), it turns off. Only a session HeatGuard started itself is turned off automatically; a manual change hands control back to you. Safety cutoffs always take priority.

| Group | Items | Detection |
| --- | --- | --- |
| AI command-line tools (checked by default) | claude, codex, gemini, aider, cursor-agent, ollama | Reads the process list (`ps`) every 20 seconds and matches the executable name, and the script name when launched by `node`, `bun`, or `python` |
| GUI apps (checked by default) | Cursor, Antigravity, Windsurf | NSWorkspace launch/terminate notifications; no polling |
| VS Code (unchecked by default) | `com.microsoft.VSCode` | Same as above |
| Custom | Comma-separated; `app:Name` for a GUI app, anything else is a command-line process name | As above |

- Automatic turn-on uses the normal administrator prompt (Touch ID can answer it; see the FAQ). It asks once per run of the watched items; after a cancel it waits until the watched item starts again.
- Under serious thermal pressure, or when a battery or unplug cutoff would fire at once, HeatGuard does not turn on automatically and says why.
- Automatic turn-off never opens a password prompt (same as the safety cutoffs). It needs the passwordless rule; without it, HeatGuard warns and retries at later checks.
- Command-line tools are matched by process name. If a tool's executable has a different name (for example a version number), add the real name under Custom. The process names above have not been individually verified on a live machine.
- Notifications: automatic on/off, safety cutoffs, and the timer all state their reason. They can be turned off in Settings; errors and warnings are always shown.
- Turning off "Turn on automatically while a selected app or tool runs" stops watching; the current session is no longer turned off automatically.

## Install from ZIP or DMG

1. Open the DMG and drag `HeatGuard.app` to `Applications`; or unzip the ZIP and drag the app to `Applications`.
2. If Gatekeeper says the developer cannot be verified, right-click the app in Finder and choose **Open**, then confirm. If macOS still blocks it, use **System Settings → Privacy & Security → Open Anyway**.
3. After verifying the source, you can also remove quarantine in Terminal: `xattr -dr com.apple.quarantine /Applications/HeatGuard.app`.
4. Choose **Enable lid-close sleep prevention** from the menu bar and authorize the administrator prompt. Installing the optional passwordless rule is separate and only runs after the user clicks and confirms it.

The default build is ad-hoc signed and not notarized, so a Gatekeeper warning is expected. Developer ID signing and Apple notarization must be configured by the publisher.

### Homebrew (own tap, not yet created)

```bash
brew install --cask IaMuSC/tap/heatguard
```

This requires the tap repository `IaMuSC/homebrew-tap` with `Casks/heatguard.rb` in it. The `Casks/heatguard.rb` in this project is the template; `release.sh` also writes `dist/heatguard.rb` with the SHA-256 filled in. The official homebrew-cask does not accept unnotarized, ad-hoc signed apps, so this route is for your own tap only. Until the tap exists, use the ZIP or DMG.

## Passwordless rule and Touch ID

`pmset` needs root. So that turning **off** needs no password and turning **on** needs only a fingerprint, HeatGuard can install one sudoers rule. **This step is optional: it is only installed after you click and confirm it in Settings or the menu.**

### What the rule contains

Path `/etc/sudoers.d/heat-guard-off`, one line (use your own login name):

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

- Only these two **exact commands** (turn-on and turn-off). No wildcards.
- Written as `root:wheel`, `0440`, and validated with `visudo -c` before it takes effect; a failed validation never overwrites an existing file.
- It grants nothing but turning lid-close sleep prevention on and off — no other root capability, no other pmset arguments.

### Three states

At launch the app checks both commands with `sudo -n -l` (checks only, never runs them):

| State | Meaning | App behavior |
| --- | --- | --- |
| Not installed | neither allowed | turn-on uses Touch ID then falls back to the administrator prompt; turn-off falls back too |
| Off-only (the 1.1.1 rule) | only `disablesleep 0` allowed | the menu shows “Upgrade passwordless rule (add turn-on)…”, Settings offers the same upgrade |
| On + off | both allowed | turn-off is passwordless; turn-on only needs Touch ID (or the device passcode) |

### Install and upgrade

1. Menu bar → **Install passwordless rule…** (or **Upgrade passwordless rule (add turn-on)…** when only turn-off is allowed). Settings has the same action.
2. The dialog shows the exact rule text and path it is about to write. Confirming it asks for **one** administrator authorization, which you give yourself on screen.
3. Upgrading writes the same file `/etc/sudoers.d/heat-guard-off`; there is nothing to delete by hand first.

### Security and uninstall

- The rule is never written on install, on launch, or on the first enable.
- To remove it, run `sudo rm /etc/sudoers.d/heat-guard-off` yourself; the app does not delete system rules.
- If `sudo -n` is refused or the rule disappears, every action falls back to the administrator-password dialog. Nothing breaks.

### Automatic turn-on never uses Touch ID

When a watched app or AI tool starts the Mac may be unattended, and a fingerprint cannot be supplied by a machine. Automatic turn-on therefore **never requires Touch ID**: it tries the passwordless rule first and falls back to the ordinary administrator prompt (once per app run; after a cancel it waits until the watched item starts again).

## Build from source

Requires Xcode Command Line Tools, Swift, `lipo`, `codesign`, `python3`, and the macOS SDK. No Xcode project or network dependencies are used.

```sh
./tests/run-tests.sh
./build.sh
./release.sh
```

`build.sh` builds an arm64 and x86_64 universal binary for macOS 13 and ad-hoc signs it to a new `build/v1.0.0-<timestamp>/HeatGuard.app` directory, preserving prior outputs. `macmon` is optional and bundled only when an arm64 binary is available. Run `python3 scripts/make-icon.py` to regenerate the app icon. `release.sh` packages the latest successful build and creates a ZIP, DMG, and SHA-256 list. `SIGN_IDENTITY` enables Developer ID signing; `NOTARY_PROFILE` submits the DMG with `notarytool`. Both require the publisher’s own credentials and profile.

## Sponsors

HeatGuard stays free and no feature is gated: sponsoring is entirely optional and unlocks nothing. The status-menu sponsor items and the About-window buttons open a sponsor page in the default browser, in two entries:

- **Ko-fi** (international): Info.plist key `HGSponsorURLKofi`
- **歐付寶 / O'Pay** (Taiwan streamer page): Info.plist key `HGSponsorURLLocal`

Both values are currently the placeholder `SPONSOR_URL_TBD`, so both entries stay hidden. A missing, empty, or placeholder value hides the entry, and only `http`/`https` URLs can ever be opened. The pre-1.1.0 keys `HGSponsorURL` and `HGSponsorAlternateURL` are read only as fallbacks when the new keys are absent. Do not fill in an account URL that has not been confirmed.

Once accounts are chosen, update both places so they stay consistent:

1. `Info.plist`: replace `HGSponsorURLKofi` / `HGSponsorURLLocal` with real `https://` URLs.
2. `.github/FUNDING.yml`: uncomment `ko_fi:` and fill in the username for Ko-fi. 歐付寶 has no built-in FUNDING key, so list it under `custom:`.

## FAQ

**Why does it need administrator authorization?** Changing system-wide sleep behavior with `pmset` requires administrator rights. HeatGuard does not disable sleep during installation or launch.

**Why might a safety cutoff fail to restore sleep?** Automatic shutdown first uses `sudo -n`, so it will not open a password prompt unattended. The optional menu item installs a rule limited to `pmset -a disablesleep 0`. If the rule is missing or fails, HeatGuard warns loudly and retries every 30 seconds.

**Why is temperature unavailable?** Temperature requires Apple Silicon and an executable `macmon`. CPU, battery, and thermal-state readings still use native sources.

**How do I uninstall?** Turn off sleep prevention, disable launch at login, then move `HeatGuard.app` to Trash. If you installed the optional sudoers rule, remove `/etc/sudoers.d/heat-guard-off` as an administrator; deleting the app does not remove that system rule.

**Can I authorize with Touch ID?** The administrator prompt for turning sleep prevention on or off is shown by macOS's authorization dialog (the app calls `osascript … with administrator privileges`). On a Mac with Touch ID, that dialog usually offers Touch ID. This has not been verified on the development Mac, because the dialog cannot be triggered without showing it; confirm it in practice. HeatGuard installs no privileged helper and does not modify `/etc`. To use Touch ID for Terminal `sudo` as well, you can add `auth       sufficient     pam_tid.so` to `/etc/pam.d/sudo_local` yourself on macOS 14 or later. That changes system configuration and needs administrator rights; removing the line reverts it.

## References

- [Apple IOPM idle-sleep assertion](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep)
- [Apple closed-display guidance](https://support.apple.com/en-us/102501)
- [Apple open-source pmset manual](https://github.com/apple-oss-distributions/PowerManagement/blob/main/pmset/pmset.1)
- [Apple SMAppService documentation](https://developer.apple.com/documentation/servicemanagement/smappservice)
- [macmon project and MIT license](https://github.com/vladkens/macmon)
