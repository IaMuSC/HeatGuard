# Changelog

## [1.3.0] - 2026-12-29

- The hover card and the menu list the three programs using the most CPU. Apps and background programs can be quit from the menu after a confirmation; system processes cannot.

## [1.2.1] - 2026-12-26

- Removed the idle check for watched AI tools; only exit and timer prompts remain.

## [1.2.0] - 2026-12-26

- High CPU load no longer turns sleep prevention off when the temperature can be read; temperature and system thermal state decide. On Macs without a temperature reading, CPU load works as before.
- If a watched AI tool stays open but idle for 30 minutes, HeatGuard asks whether to turn off (10 seconds; no answer turns it off).

## [1.1.4] - 2026-12-24

- Fixed a security hole in installing the passwordless rule. The risk existed only for the few seconds of installation; normal use is not affected.
- Updates can be downloaded and installed from inside the app (from 1.1.3, upgrade by hand once).
- Turning on without the passwordless rule now shows a warning first.
- Small fixes to the menu status, retry behavior, and uninstall script.

## [1.1.3] - 2026-12-23

- 10-second prompts when the timer ends or a watched AI tool exits.
- Automation requires the passwordless rule; the auto-off timer is off by default.
- Optional crash-recovery tool and uninstall script.
- Interface and README in 繁體中文, English, 日本語, 한국어.
- No password prompt during logout or shutdown.
- No Touch ID (the 1.1.2 Touch ID item is not in this version).

## [1.1.2] - 2026-12-11

- Touch ID before turning on (later removed, see 1.1.3).
- The passwordless rule covers turn-on as well as turn-off.
- Fixed the blank app icon and the menu-bar icon not updating.

## [1.1.1] - 2026-12-10

- Fixed a crash when opening the menu, and the passwordless rule not being detected.

## [1.1.0] - 2026-12-10

- Automatic on/off while chosen tools run, plus notifications.

## [1.0.1] - 2026-12-10

- Sponsor links and lower background usage.

## [1.0.0] - 2026-12-10

- First release.
