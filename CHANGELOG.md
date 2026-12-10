# Changelog

All notable changes to this project are documented here.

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
