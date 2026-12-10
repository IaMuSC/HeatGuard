# Changelog

All notable changes to this project are documented here.

## [1.1.2] - 2026-12-11

### Added

- Touch ID before a manual turn-on. Manual enable now runs a LocalAuthentication check (`LAContext`, `.deviceOwnerAuthentication`, so the device password is the fallback) and then the passwordless `sudo -n /usr/bin/pmset -a disablesleep 1`, so a fingerprint turns sleep prevention on without typing an administrator password. A new Settings switch "Require Touch ID to turn on" is on by default, with a help line that states automatic turn-on is unattended and therefore never asks for Touch ID. Cancellation and unavailable biometrics are handled, and the administrator dialog remains the fallback when the rule is missing or `sudo -n` is refused. The LocalAuthentication framework is linked in `build.sh` and in the test build.
- Passwordless rule states and an in-app upgrade. The optional sudoers rule now covers both exact commands, `/usr/bin/pmset -a disablesleep 1` and `/usr/bin/pmset -a disablesleep 0`, with no wildcard. On each launch the app checks both commands with `sudo -n -l` (checks only, never runs them) and reports one of three states: not installed, turn-off only (the 1.1.0/1.1.1 rule), or turn-on + turn-off. When only the turn-off half is allowed, the menu and Settings offer "升級免密碼權限（加入開啟）…" / "Upgrade passwordless rule (add turn-on)…", which rewrites the same `/etc/sudoers.d/heat-guard-off` file. Installing still requires one administrator prompt that Mu clicks himself.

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
