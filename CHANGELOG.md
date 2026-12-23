# Changelog

All notable changes to this project are documented here.

## [1.1.4] - 2026-12-24

### Security

- Fixed the install step of the passwordless rule. Before, the rule text was written to a temporary file that any program running as the same user could change, and root read that file after the administrator password was entered. Root now writes the rule text directly into the install script and creates its own temporary file inside `/etc/sudoers.d`, checks it with `visudo`, and moves it into place. Nothing the user can write is read during installation.
  - This needed malware already running as your user, and it could only act during the moment you entered the administrator password to install the rule. It did not affect normal use.

### Changed

- Updates can be downloaded and installed from inside the app. The ZIP is checked against `SHA256SUMS.txt`, the app's version and signature are verified, and the current app is replaced after you confirm. Updating is refused while sleep prevention is on. The automatic notification still only opens the release page, and upgrading from 1.1.3 is manual.
- Turning sleep on by hand without the complete rule (turn-on and turn-off) now shows a warning first: safety cutoffs cannot restore sleep unattended. The window offers 安裝權限…, 仍要開啟, and 取消. Nothing is turned on until you choose.
- While sleep is held and the rule does not allow passwordless turn-off, the menu shows 「⚠️ 安全自動關閉未啟用」.
- After a failed automatic turn-off, HeatGuard retries only once the rule allows passwordless turn-off. Without the rule it does not retry or ask for a password.
- `scripts/uninstall.sh` stops if it cannot read the sleep state, instead of continuing to remove the rule.
- Info.plist lists the four languages (`CFBundleLocalizations`).

### Removed

- `HANDOFF.md` from the repository, and an ignore rule so it is not added again.
- Personal names from the public files and the localization review sheet.

## [1.1.3] - 2026-12-23

### Added

- Two 10-second countdown prompts (`SessionPromptWindow`). Changing the popup choice does not restart or cancel the countdown.
  - **Auto-off timer expired**: 延長 1 小時 / 延長 2 小時 (extend; the timer is kept), 關閉自動計時 (turn off the auto-off timer for this session), or 關閉合蓋不睡 (turn off). When a watched AI tool is running, a small grey line says 「偵測到 OO 使用中」.
  - **Watched AI tool exited** (only when automatic turn-off is on): 繼續保持合蓋不睡 or 關閉合蓋不睡. There is no extend choice.
  - No answer within 10 seconds, or closing the window, turns sleep prevention off through the automatic path, which never asks for a password.
- Crash-recovery watchdog: `scripts/install-watchdog.sh` installs the per-user LaunchAgent `com.heatguard.watchdog`, which runs `scripts/heatguard-watchdog.sh` every 60 seconds. If an ownership record exists and HeatGuard is not running, it restores sleep with `sudo -n` (never prompts). If that fails, the record is kept and the next run retries.
- `scripts/uninstall.sh` (run with `sudo`) restores normal sleep, removes `/etc/sudoers.d/heat-guard-off`, and removes the watchdog agent for the user who ran `sudo`.
- Switch-after check: after each sleep change HeatGuard reads `pmset` back, and a mismatch shows a warning.
- Menu: 「延長 1 小時」 while the auto-off timer runs. 「立即恢復睡眠…」 appears only while an automatic turn-off is pending.
- One notice when the auto-off timer has 5 minutes left.
- Status line: 「狀態：🟢 使用中，OO 後自動關閉」, 「使用中，OO 結束後自動關閉」 (with the AI names), or 「使用中」. The menu-bar hover card shows the time left before auto-off. Relaunching HeatGuard restarts the countdown.
- Settings → 一般: a manual update-check icon button next to 「自動檢查更新（每天最多一次）」. It opens the GitHub release page; nothing is downloaded or installed.
- Settings → 進階 explains the yellow threshold (warning only) and the red threshold (automatic turn-off after the consecutive-check count).
- Interface in zh-TW, English, 日本語, and 한국어, with a language picker (system / zh / en / ja / ko). README in the same four languages.
- Self-tests for the automation gating, the prompt choices and countdown labels, the charity link, and the update-check rules.

### Changed

- Automation (automatic turn-on, automatic turn-off, the auto-off timer, and the AI-exit prompt) needs the complete passwordless rule (turn-on and turn-off). Without it, those settings are greyed out in Settings, placed below the rule section, and do nothing at runtime.
- The auto-off timer defaults to off (`autoOffMinutes = 0`). The 2-minute grace period is removed.
- A failed automatic turn-off or safety cutoff is not retried. HeatGuard notifies once, keeps the ownership record, and shows the reason with 「立即恢復睡眠…」 in the menu and in the notification. The password dialog appears only after the user chooses that item.
- Automatic turn-on without the turn-on permission is skipped with a notice; no password dialog is shown.
- Settings 「確定」 only saves. It never installs or changes the passwordless rule.
- The menu no longer has 「檢查更新…」. The update check lives only in Settings.
- The About window no longer shows the charity link. The menu item 「公益捐款：芒草心慈善協會」 stays and opens https://www.homelesstaiwan.org/. HeatGuard only links to the organization; it collects no money and handles no donations. Sponsor entries stay hidden while their Info.plist values are placeholders.
- Quitting: only the menu's 結束 can show the administrator prompt, and only when a restore is needed. Quit from the Dock, Activity Monitor, or any other path restores without a prompt; if the restore fails, the next launch asks.
- Developer name and copyright are now IaMuS; the project URL in Info.plist is `https://github.com/IaMuSC/HeatGuard`.

### Fixed

- Logout or shutdown no longer opens a password dialog during termination (`TerminationPolicy`).

### Notes

- Not notarized (ad-hoc signed). macOS 13 or later; universal binary (Apple Silicon and Intel).
- Temperature is read only on Apple Silicon; on Intel the temperature cutoff does not work.
- No Touch ID in 1.1.3. The 1.1.2 Touch ID entry below describes code that was removed from the source before 1.1.3 (`c0fa3fa`).

## [1.1.2] - 2026-12-11

### Added

- Touch ID before a manual turn-on (**correction:** this item is not in the 1.1.3 source; see the 1.1.3 Fixed section). Manual enable now runs a LocalAuthentication check (`LAContext`, `.deviceOwnerAuthentication`, so the device password is the fallback) and then the passwordless `sudo -n /usr/bin/pmset -a disablesleep 1`, so a fingerprint turns sleep prevention on without typing an administrator password. A new Settings switch "Require Touch ID to turn on" is on by default, with a help line that states automatic turn-on is unattended and therefore never asks for Touch ID. Cancellation and unavailable biometrics are handled, and the administrator dialog remains the fallback when the rule is missing or `sudo -n` is refused. The LocalAuthentication framework is linked in `build.sh` and in the test build.
- Passwordless rule states and an in-app upgrade. The optional sudoers rule now covers both exact commands, `/usr/bin/pmset -a disablesleep 1` and `/usr/bin/pmset -a disablesleep 0`, with no wildcard. On each launch the app checks both commands with `sudo -n -l` (checks only, never runs them) and reports one of three states: not installed, turn-off only (the 1.1.0/1.1.1 rule), or turn-on + turn-off. When only the turn-off half is allowed, the menu and Settings offer "升級免密碼權限（加入開啟）…" / "Upgrade passwordless rule (add turn-on)…", which rewrites the same `/etc/sudoers.d/heat-guard-off` file. Installing still requires one administrator prompt that the user clicks.

### Fixed

- The app icon was blank in Finder. `Resources/AppIcon.icns` was built from a partial set that contained only `icp4`–`ic10` PNG chunks, so modern macOS had no `ic11`–`ic14` (and no legacy `is32`/`s8mk`) to read. `scripts/make-icon.py` now writes a complete `.iconset` (16 through 512 plus their `@2x`, ending with a 1024 master) and `iconutil` assembles the icns from it, so the file carries the full `ic04`–`ic14` range. `CFBundleIconFile` is `AppIcon.icns`. Verified by rendering freshly copied and zip-extracted bundles with `NSWorkspace.icon(forFile:)`, which avoids any icon cache.
- The menu-bar cup stayed empty after turning sleep prevention on. The status item is now refreshed from the state on every change — after an enable or disable completes and after each sample re-reads `SleepDisabled` — regardless of whether the menu is open, so an external `pmset` is picked up too. A read that was already in flight when a local change completed could carry the pre-change `SleepDisabled` and flip the cup back; the controller now drops only that stale value from such a read while keeping its other fields. `StatusIcon.appearance` derives the symbol from the state alone, and both the mapping and the stale-read case are covered by self-tests.

### Changed

- Settings labels rewritten in plain words for both languages, each with a help line: 「連續幾次過熱才自動關閉」 / "Overheat checks before turning off" says one check is one sample every N seconds (the real configured interval), so 3 means about 3 × N seconds of overheating before it turns off; 「其他要監看的程式」 / "Other apps to watch" takes `app:Name` for a GUI app and a plain name for a command-line process, comma-separated, with `app:Xcode` and `python` as examples.
- README documents the rule contents, the three rule states, the upgrade path, the uninstall command (`sudo rm /etc/sudoers.d/heat-guard-off`, run by the user), and the security note that the rule is never written without an explicit, in-person administrator prompt.
- Homebrew cask template in `Casks/heatguard.rb` tracks the current version.

## [1.1.1] - 2026-12-10

### Fixed

- Crash when the status menu was opened after launch. Once the sudoers check finished, the app added a row to the menu while the menu was open. AppKit then raised an Objective-C exception and the app quit, which removed the menu-bar icon. An open menu now gets text and check-mark updates only. Any change in the number or kind of items waits until the menu closes. The rule is covered by selftests. The crash itself was not reproduced on the development Mac, either before or after the fix.
- The app did not recognize the optional sudoers rule. The rule on disk is `/etc/sudoers.d/heat-guard-off`, but the app expected `heatguard-off`, and it tried to read a file that a normal user cannot read. Detection now asks sudo whether the exact allowed command (`/usr/bin/pmset -a disablesleep 0`) is permitted, without running it.
- Turning sleep off with the rule installed waited only 5 seconds for `sudo -n`. That limit is now 15 seconds, so a slower check no longer falls through to the administrator prompt. The cause of the prompt seen on 1.1.0 is not confirmed.

### Changed

- The sudoers install target is `/etc/sudoers.d/heat-guard-off`. The README uninstall note uses the same name. A rule installed under the old name `heatguard-off` must be removed by hand.

## [1.1.0] - 2026-12-10

### Added

- Automatic on/off while chosen apps or tools run. Presets: AI command-line tools (claude, codex, gemini, aider, cursor-agent, ollama), GUI apps (Cursor, Antigravity, Windsurf), and VS Code (off by default). Custom entries are supported. HeatGuard turns sleep prevention off automatically only for a session it started, after a grace period (default 2 minutes, configurable).
- Notifications for automatic on/off, safety cutoffs, and the timer, each with its reason. A Settings switch turns event notices off; errors and warnings always show.
- Two sponsor destinations: Ko-fi (`HGSponsorURLKofi`) and 歐付寶 (`HGSponsorURLLocal`), each with its own menu item and About button.
- Homebrew cask template in `Casks/heatguard.rb` for an own tap. `release.sh` writes `dist/heatguard.rb` with the SHA-256 filled in. Official homebrew-cask is not used because it does not accept unnotarized apps.
- Self-tests for the automatic on/off rules and CLI process matching.

### Changed

- Sponsor keys: `HGSponsorURL` and `HGSponsorAlternateURL` are read only as fallbacks when the new keys are absent.
- The administrator prompt for enabling is unchanged and can be answered with Touch ID on Macs that offer it in the macOS dialog. This was not verified on the development Mac. See the README FAQ for the limits.

## [1.0.1] - 2026-12-10

### Added

- Sponsor support: a "贊助 / Sponsor" status-menu item and an About-window button that open the destination from Info.plist (`HGSponsorURL`, optional `HGSponsorAlternateURL`) in the default browser. Entries stay hidden while the values are missing, empty, or a `SPONSOR_URL_TBD` placeholder, and only http/https URLs can be opened. The app remains free and no feature is gated.
- `.github/FUNDING.yml` with commented placeholder entries.

### Changed

- Sampling no longer blocks the main thread: the ownership write moved off the main queue, the sudoers status check (`stat` + `visudo`) no longer runs at launch and is only done when the menu opens, and the menu body is rebuilt on open instead of every 30-second sample.
- The sample timer became a dispatch timer with a five-second leeway so the kernel can coalesce the wakeup.
- Status-bar symbol images are resolved once instead of on every sample.
- The optional `macmon` helper is read until its first JSON line and is then stopped, and only one pipe reader is used instead of two.
- Build strips symbols and dead-strips, reducing mapped code pages.

## [1.0.0] - 2026-12-10

### Added

- Split the menu-bar app into power control, sampling, settings, localization, and UI modules.
- Track ownership of `SleepDisabled`, restore owned state on termination paths, and offer stale-marker recovery.
- Add CPU, temperature, thermal-state, battery, unplugged, and timer safety cutoffs.
- Add native CPU and IOKit battery sampling, optional Apple Silicon `macmon`, settings, About panel, login item, and bilingual menu UI.
- Add opt-in sudoers installation, reproducible app icon, universal build, release archives, and fake-backend safety tests.

### Changed

- Missing temperature and CPU readings are shown as unavailable instead of being treated as zero.
- The app never automatically disables a sleep setting owned by another process.
