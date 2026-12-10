# Changelog

All notable changes to this project are documented here.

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
