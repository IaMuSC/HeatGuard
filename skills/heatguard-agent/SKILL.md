---
name: heatguard-agent
description: Build, test, install, and remove HeatGuard, a macOS menu-bar app that keeps the Mac awake with the lid closed. Use when asked to set up, check, or uninstall HeatGuard, or to run its tests or build.
---

# HeatGuard for agents

HeatGuard turns sleep off with `pmset -a disablesleep 1` and restores it with `0`.
Changing that setting needs root. HeatGuard can use an optional sudoers rule
(`/etc/sudoers.d/heat-guard-off`) that allows only those two exact commands
without a password.

## Rules for agents

- Do not install the sudoers rule or the crash-recovery agent unless the user asks.
- Never turn sleep off on the user's behalf. Only the user turns it on, in the app.
- Before uninstalling, check `pmset -g | grep SleepDisabled`. If it is `1`, tell the
  user first; `scripts/uninstall.sh` restores sleep before removing the rule.
- Ask for the user's password yourself only through their own Terminal. Do not
  enter it into any prompt.

## Common tasks

Run from the repository root.

| Task | Command |
|---|---|
| Self-test | `./Tests/run-tests.sh` (must print `SELFTEST PASS`) |
| Build | `./build.sh` (writes `build/v<version>-<time>-<pid>/HeatGuard.app`) |
| Install the crash-recovery agent (no password) | `bash scripts/install-watchdog.sh` |
| Check the crash-recovery agent | `launchctl print gui/$(id -u)/com.heatguard.watchdog \| head -5` |
| Remove the rule and the agent (needs password) | `sudo bash scripts/uninstall.sh` |
| Check sleep state | `pmset -g \| grep SleepDisabled` |

## What the crash-recovery agent does

It runs `scripts/heatguard-watchdog.sh` every 60 seconds. If HeatGuard wrote an
ownership record (`~/Library/Application Support/HeatGuard/state.json`) and the
process is no longer running, it restores sleep with the passwordless rule. While
HeatGuard runs, it does nothing. Log: `~/Library/Logs/HeatGuard-watchdog.log`.

## Not available yet

- Command-line control of a running app (start, extend, status). It needs a
  safe channel to the running app and is not built.
- Installing a released version from GitHub. Use `docs/releasing.md` for release steps.
