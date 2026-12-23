# HeatGuard 1.1.4 Release Notes

## 中文

### 安全性修正

- 修正安裝免密碼權限時的一個安全漏洞。只在安裝那幾秒內有風險，一般使用不受影響。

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

- Fixed a security hole in installing the passwordless rule. The risk existed only for the few seconds of installation; normal use is not affected.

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
