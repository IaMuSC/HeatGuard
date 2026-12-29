# HeatGuard (合蓋不睡)

[繁體中文](README.md) | English | [日本語](README.ja.md) | [한국어](README.ko.md)

A macOS menu-bar app. When it is on, your Mac keeps working with the lid closed. It restores sleep on overheating, high CPU load, or low battery.

> **Without the passwordless rule, safety cutoffs cannot restore sleep by themselves.** Install the rule first, and do not put a running Mac in a bag.

## Install

- Requires macOS 13 or later (Apple Silicon and Intel).
- Download from [GitHub Releases](https://github.com/IaMuSC/HeatGuard/releases).
- The app is not notarized by Apple, so the first launch is blocked. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

## Use

Choose **Keep awake with lid closed** from the menu bar, and choose it again to turn it off. Thresholds, automation, notifications, and language are in **Settings…**.

## Safety cutoffs

| Item | Default |
| --- | --- |
| CPU | warns at 75%; turns off at 85% only when temperature cannot be read |
| Temperature | warns at 65°C, turns off at 80°C (not available on Intel) |
| System thermal state | turns off at serious / critical |
| Battery | turns off at 20% or below on battery power |
| Unplugged, timer | off by default |

It does not turn itself back on after a cutoff. These checks do not guarantee your hardware is safe.

## Automatic on and off

In **Settings… → Auto-turn-on**, tick the tools to watch. HeatGuard turns on while they run. When they exit, or the timer ends, it asks for 10 seconds and turns off if you do not answer. This needs the passwordless rule.

## Top CPU programs

The menu lists the three programs using the most CPU (share of the whole Mac). Apps and background programs can be quit after a confirmation; system processes cannot. Unsaved work may be lost.

## Passwordless rule

Click **Install…** in Settings and enter your administrator password once. The rule is saved to `/etc/sudoers.d/heat-guard-off` and allows only these two commands:

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

To remove it, click **Remove…** in Settings.

## Updates

Check in **Settings → General**. When there is a new version, choose **Download and Update Now**. Turn HeatGuard off first. From 1.1.3, download once by hand.

## Privacy and donation

No personal data is collected. The only connection is the GitHub update check, which you can turn off. The donation menu item is just a link to [Homeless Taiwan (芒草心)](https://www.homelesstaiwan.org/); HeatGuard handles no money.

## Uninstall

1. Turn HeatGuard off and disable launch at login.
2. Remove the passwordless rule in Settings.
3. Move `HeatGuard.app` to the Trash.

If you installed the crash-recovery tool, run `sudo bash scripts/uninstall.sh` from the source folder instead.

## Development

```sh
./Tests/run-tests.sh
./build.sh
./release.sh
```

Optional crash recovery: `bash scripts/install-watchdog.sh`. Notes for AI agents: `skills/heatguard-agent/SKILL.md`.

[MIT License](LICENSE). Temperature reading uses [macmon](https://github.com/vladkens/macmon); see `THIRD_PARTY_NOTICES.md`.
