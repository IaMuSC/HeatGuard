# Changelog

All notable changes to this project are documented here.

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
