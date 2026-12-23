# HeatGuard 1.1.3 發行說明（GitHub Release 內文）

繁體中文 | [English](#english)

## 重點

- **兩個 10 秒確認視窗**：自動關閉計時到時，可選延長 1 或 2 小時、關閉自動計時，或關閉合蓋不睡；AI 工具結束時，可選繼續保持或關閉。10 秒內沒有選擇，就會關閉合蓋不睡（恢復睡眠）。
- **自動化需要完整的免密碼權限**：自動開啟、自動關閉與自動關閉計時器未就緒時會灰化並停用。自動關閉計時器預設關閉，寬限時間已移除。
- **崩潰復原**：可選安裝 watchdog（`scripts/install-watchdog.sh`）。HeatGuard 消失時，會替你恢復睡眠。
- **解除安裝腳本**：`scripts/uninstall.sh` 會移除免密碼權限與 watchdog。
- **更新檢查只在設定中**：「設定 → 一般」的更新圖示會開啟發行頁面，**不會自動下載或安裝**。
- **自動關閉失敗不再反覆重試**：選單顯示原因與「立即恢復睡眠…」，只在你點選時才要求管理員密碼。
- **設定的「確定」不再安裝權限**：只儲存設定。
- **結束與登出**：只有選單的「結束」會在必要時要求管理員密碼；登出、關機及其他結束方式不跳視窗。
- **關於視窗不再有公益捐款連結**；選單中的「公益捐款：芒草心慈善協會」仍保留，HeatGuard 只是連結，不收費、不經手捐款。
- **文件更正**：1.1.2 說明中的 Touch ID 功能不在 1.1.3 原始碼中；目前沒有 Touch ID 功能。
- 介面與 README 提供繁體中文、English、日本語、한국어四種語言。

## 系統需求與注意事項

- macOS 13 以上；universal 版本（Apple Silicon 與 Intel 皆可執行）。
- 溫度只在 Apple Silicon 讀取。Intel 上溫度截止不生效，其他截止仍有效。
- 尚未經過 Apple 公證（ad-hoc 簽章）。第一次開啟請依 README 的 Gatekeeper 步驟操作。

## 免密碼權限（可選）

規則只允許 `pmset -a disablesleep 1` 與 `pmset -a disablesleep 0` 兩個完整命令，安裝需要一次管理員密碼。沒有此權限時的行為見 README「沒有免密碼權限時會發生什麼」。

---

<a id="english"></a>

# HeatGuard 1.1.3 release notes (English)

[繁體中文](#重點) | English

## Highlights

- **Two 10-second confirmation windows**: when the auto-off timer expires, you can extend it by 1 or 2 hours, turn off the auto-off timer, or turn off sleep prevention. When a watched AI tool exits, you can keep sleep prevention on or turn it off. With no answer within 10 seconds, sleep prevention is turned off and sleep is restored. The windows cannot be cancelled by changing the choice in the popup.
- **Automation needs the complete passwordless rule**: automatic turn-on, automatic turn-off, and the auto-off timer are greyed out and disabled until the rule (turn-on and turn-off) is installed. The auto-off timer is off by default. The grace period has been removed.
- **Crash recovery**: an optional watchdog (`scripts/install-watchdog.sh`) restores sleep if HeatGuard is gone.
- **Uninstall script**: `scripts/uninstall.sh` removes the passwordless rule and the watchdog.
- **Update check only in Settings**: the icon button next to automatic checks in Settings → General opens the release page. **Nothing is downloaded or installed automatically.**
- **Failed automatic turn-off is not retried**: the menu shows the reason and 「立即恢復睡眠…」 / "Restore sleep now…"; the administrator password is requested only when you choose it.
- **Settings OK no longer installs anything**: it only saves.
- **Quit and logout**: only the menu's Quit can ask for the administrator password, and only when needed. Logout, shutdown, and other quit paths never show a dialog.
- **Charity link**: the menu item 「公益捐款：芒草心慈善協會」 / "Donate to charity: Homeless Taiwan" stays. The About window no longer has it. HeatGuard is only a link: it collects no money and handles no donations.
- **Documentation corrections**: the Touch ID option described for 1.1.2 is not in the 1.1.3 source. There is no Touch ID feature in 1.1.3.
- The interface and README are available in 繁體中文, English, 日本語, and 한국어.

## Requirements and notes

- macOS 13 or later; universal binary (Apple Silicon and Intel).
- Temperature is read only on Apple Silicon. On Intel the temperature cutoff does not work; the other cutoffs do.
- Not notarized (ad-hoc signed). For the first launch, follow the Gatekeeper steps in the README.

## Passwordless rule (optional)

The rule allows only the two exact commands `pmset -a disablesleep 1` and `pmset -a disablesleep 0`. Installing it needs one administrator password. For what happens without it, see "What happens without the passwordless rule" in the README.
