# HeatGuard 1.1.4 Release Notes

## 中文

### 安全性修正

- 修正安裝免密碼權限時的權限提升問題。先前規則內容會先寫入使用者可寫的暫存檔，輸入管理員密碼後 root 才讀取它，同一使用者的其他程式可能在這段時間替換內容。現在 root 直接把規則寫入安裝腳本，在 `/etc/sudoers.d` 內建立自己的暫存檔，用 `visudo` 檢查後才換上正式檔案，安裝時不再讀取使用者可寫的檔案。
- 此問題需要電腦上已有以同一使用者身分執行的惡意程式，且只在你輸入管理員密碼安裝規則的那一刻可能被利用。一般使用不受影響。

### 變更

- 手動開啟合蓋不睡時，若尚未安裝完整免密碼權限，會先跳出警告：過熱或低電量時無法自動恢復睡眠。可選擇安裝權限、仍要開啟或取消；未選擇前不會開啟。
- 睡眠保持中且權限不允許免密碼關閉時，選單會顯示「⚠️ 安全自動關閉未啟用」。
- 自動關閉失敗後，只有在權限允許免密碼關閉時才會再次嘗試；沒有權限時不重試，也不跳出密碼視窗。
- 解除安裝腳本在無法讀取睡眠狀態時會停止，不會繼續移除規則。
- Info.plist 列出四種語言。

### 移除

- 版本庫中的 `HANDOFF.md`。
- 公開檔案與本地化對照表中的個人姓名。

## English

### Security fix

- Fixed a privilege-escalation risk in installing the passwordless rule. The rule text used to be written to a temporary file that any program running as the same user could change before root read it after the administrator password was entered. Root now writes the rule text directly into the install script, creates its own temporary file in `/etc/sudoers.d`, checks it with `visudo`, and moves it into place. Installation no longer reads any file the user can write.
- This required malware already running as your user, and it could only act at the moment you entered the administrator password to install the rule. Normal use is not affected.

### Changes

- Turning sleep on by hand without the complete passwordless rule now shows a warning first: safety cutoffs cannot restore sleep unattended. You can install the permission, turn on anyway, or cancel. Nothing turns on until you choose.
- While sleep is held and the rule does not allow passwordless turn-off, the menu shows "⚠️ Automatic safety turn-off is not active".
- After a failed automatic turn-off, HeatGuard retries only once the rule allows passwordless turn-off. Without it, there is no retry and no password prompt.
- `scripts/uninstall.sh` stops if it cannot read the sleep state instead of continuing to remove the rule.
- Info.plist lists the four supported languages.

### Removed

- `HANDOFF.md` from the repository.
- Personal names from public files and the localization review sheet.

## Notice

The app is ad-hoc signed and not notarized. macOS warns on first launch.
