# HeatGuard 0.1.0 Review

Review date: 2026-12-10. The source reviewed is the original `Sources/main.swift` from commit `8211bfc`.

## Safety and baseline evidence

- Initial and final read-only checks in the baseline review showed `SleepDisabled 1`. No setting-changing `pmset` command, `sudo`, or `/etc` edit was run.
- `pmset -g batt` reported AC power and 80% battery. `pmset -g assertions` showed a `PreventUserIdleSystemSleep` assertion from `coreaudiod`; it does not establish lid-close prevention.
- `pmset -g therm` returned error `0xe00002bc` for thermal warning, performance warning, and CPU power status.
- `pgrep -x HeatGuard` could not enumerate processes (`sysmon request failed with error: sysmond service not found`). `ps` was denied with `operation not permitted`, so no live HeatGuard PID or CPU/RSS baseline could be verified.
- The original app at `~/Applications/HeatGuard.app` passed `codesign --verify --deep --strict --verbose=2`; its executable is arm64. The isolated original build also passed verification and was arm64-only.
- The original `build.sh` deletes its local `build/` directory, so it was run only in `build/phase1-original-check/`, an isolated export of commit `8211bfc`. The copied script received only a `-module-cache-path` pointing inside that isolated build directory. It built successfully without touching the existing `build/HeatGuard.app` or either backup.
- The isolated original binary's read-only `--sample` output was `sleepDisabled=true busy=-1 temp=nil therm=1`. `pmset -g` continued to show `SleepDisabled 1`.
- macmon's direct sample returned `Failed to create subscription`; the original sample did not obtain a temperature. No lid-close, heat, battery-drain, or privilege-prompt scenario was tested.

## How the original prevents clamshell sleep

Original `setSleep(true, ...)` executes `pmset -a disablesleep 1` through AppleScript's `do shell script ... with administrator privileges`. This is a system-wide power setting, not an assertion tied to the app's lifetime. It is the mechanism the original uses to request lid-close sleep prevention; modifying `pmset` settings requires administrator privileges.

An ordinary IOPM idle-sleep assertion such as `PreventUserIdleSystemSleep` prevents idle sleep but does not, by itself, guarantee clamshell sleep prevention. Apple's closed-display setup guidance covers a powered Mac with an external display and input devices. HeatGuard uses `disablesleep` because the requested use case may have no external display. This review did not close the lid, so the behavior was not physically verified on this Mac.

The setting is broad and persists after the app exits. If the Mac is closed while this remains on, it may stay awake and heat or drain its battery in a bag.

## Verified defects and risks

The following are confirmed by reading the original source; runtime observations are called out separately.

### High risk

1. **No ownership tracking.** The original reads only the global `SleepDisabled` value. It cannot tell whether HeatGuard, the user, another app, or a previous HeatGuard process enabled it.
2. **No restoration on exit.** There is no ownership marker, `applicationShouldTerminate`, `applicationWillTerminate`, signal handler, or logout/shutdown handler. If HeatGuard enabled the setting, quitting or crashing leaves it enabled.
3. **No battery cutoff or unplug cutoff.** The original does not read battery charge or AC state.
4. **No automatic-off timer.** The app can keep the system awake indefinitely until the user manually turns it off.
5. **Missing readings are treated as safe.** The sampling path uses `cpuBusy() ?? 0` and `cpuTemp() ?? 0`; unavailable or malformed readings therefore look like 0% CPU and 0°C. The baseline `--sample` observed unavailable CPU/temperature (`busy=-1`, `temp=nil`), confirming those sources were unavailable during this run.

### Medium risk

6. **Automatic-off does not have a password prompt or retry.** It calls `sudo -n ... disablesleep 0` with `allowPrompt: false`. Without the matching sudoers permission, the change fails. The source does send a notification on failure, so “always silent” is not confirmed; it does not retry and does not check whether notification delivery succeeded.
7. **Some subprocesses run synchronously on the main thread.** Periodic sampling uses a serial background queue, but `menuWillOpen`, `refreshIcon`, and toggle discovery call `sleepDisabled()` synchronously. The shared `run` helper has no timeout and drains stdout before stderr, so a stuck or verbose child can block its caller. `--sample` also runs its probes synchronously.
8. **Text parsing is fragile.** CPU depends on `top` output, thermal status depends on `pmset -g therm`, and state depends on `pmset -g`. The thermal command returned errors on this Mac; `top` did not produce a usable busy value in `--sample`.
9. **AppleScript notification text is not escaped.** `notify` interpolates title/body directly into quoted AppleScript. Quotes, backslashes, or newlines can break the generated script. The fixed sleep command only uses `0` or `1`, but the generic notification helper is unsafe for arbitrary strings.
10. **Architecture/dependency handling is incomplete.** The original executable is arm64-only. `build.sh` defaults to `/opt/homebrew/bin/macmon`, fails if it is missing, and does not verify macmon's architecture before bundling it. The original `--sample` returned no temperature here.
11. **No stale-state recovery.** A later launch cannot identify a previous crashed owner, offer restoration/adoption, or explain why sleep remains disabled.

### Release completeness

12. No app icon, About window, version/build display, MIT license file, or macmon/project attribution.
13. `Info.plist` reports version 0.1.0 and lacks the requested icon, copyright, and development-localization metadata.
14. The interface is Traditional Chinese only.
15. There is no automated fake-backend suite for cutoffs, ownership, restoration, script escaping, or sudoers generation.
16. There is no ZIP/DMG release flow, checksum, or documented signing/notarization process.

## Design implications for 1.0.0

- Record PID and process start time before enabling the global setting; automatically restore only when that marker belongs to this HeatGuard process.
- Keep a real asynchronous power backend and an in-memory fake. Tests must never change `pmset` settings or run `sudo`.
- Attempt restoration on quit, termination, signals, and logout/shutdown. Try passwordless `sudo -n` for automatic safety cutoffs, warn on failure, retain ownership, and retry.
- Treat unavailable sensor data as unavailable. Keep CPU/temperature thresholds and add thermal, battery, unplug, and timer policies as pure logic.
- Prefer `host_statistics`, IOKit power-source data, and `ProcessInfo.thermalState`; keep macmon optional and Apple-Silicon-only.
- Escape AppleScript strings; validate any optional sudoers rule with `visudo -cf` before installation, install only after an explicit user action, and test generated commands as strings only.
