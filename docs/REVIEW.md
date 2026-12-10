# HeatGuard 0.1.0 Review

Review date: 2026-12-10. The reviewed source is the original `Sources/main.swift` from commit `8211bfc`.

## Baseline safety and environment

- The review began with `SleepDisabled 1`; this is a live remote-controlled Mac and the value was not changed.
- The original installed app was already running as PID 23694 from `~/Applications/HeatGuard.app`.
- Five one-second `ps` samples showed 0.0% CPU and approximately 47.9 MiB RSS (49,120–49,152 KiB).
- The installed and rebuilt original apps passed `codesign --verify`; both executables were arm64-only.
- Read-only power inspection showed AC power, an 80% battery, and `SleepDisabled 1`.
- No lid was closed, no power setting was changed, and no privilege-escalation command was run during this review.

## How the original prevents clamshell sleep

`setSleep(true, ...)` runs `pmset -a disablesleep 1` through AppleScript's `do shell script ... with administrator privileges`. This is a persistent, system-wide power-management setting, not merely an assertion tied to the app's lifetime. On supported Apple portable Macs it disables the normal sleep policy, including lid-close sleep, which is why this app can work without an external display.

Ordinary `IOPMAssertion` objects such as `PreventUserIdleSystemSleep` do **not**, by themselves, reliably prevent clamshell sleep on a MacBook with no external display/power configuration accepted by macOS. HeatGuard therefore cannot be replaced by a sandbox-friendly assertion alone if lid-closed operation without an external display is a requirement. `pmset -a disablesleep` changes global power policy and setting it requires administrator privileges.

This mechanism is intentionally broad: it affects the whole machine, persists across app termination, and can leave a laptop awake in a bag. Physical lid-close behavior could not be tested safely during this review.

## Baseline build and sample

Commands and observed results:

```text
$ ./build.sh
build/HeatGuard.app: replacing existing signature
built: build/HeatGuard.app

$ ./build/HeatGuard.app/Contents/MacOS/HeatGuard --sample
sleepDisabled=true busy=22 temp=53.846973 therm=0
# elapsed: 3.22 s

$ codesign --verify --deep --strict --verbose=2 build/HeatGuard.app
build/HeatGuard.app: valid on disk
build/HeatGuard.app: satisfies its Designated Requirement

$ plutil -lint build/HeatGuard.app/Contents/Info.plist
build/HeatGuard.app/Contents/Info.plist: OK

$ lipo -info build/HeatGuard.app/Contents/Resources/macmon
Non-fat file: ... is architecture: arm64
```

The sample was read-only with respect to power settings. It used the bundled Homebrew macmon 0.12.2 successfully on this Apple Silicon machine.

## Verified defects and risks

### Critical / high

1. **No ownership tracking.** The original treats any `SleepDisabled == 1` as its own and toggles it off. It cannot distinguish a setting it enabled from one deliberately enabled by the user, another app, or an earlier HeatGuard process.
2. **No restoration on quit or termination.** There is no `applicationWillTerminate`, signal handling, logout/shutdown handling, or persistent ownership marker. Quitting or a normal termination leaves `disablesleep` unchanged. A crash, `SIGKILL`, or power loss can leave it enabled indefinitely.
3. **No battery protection.** There is no low-battery cutoff and no option to restore sleep when AC is unplugged. This is especially risky with a persistent no-sleep policy.
4. **No automatic-off timer.** The no-sleep state has no time limit or remaining-time display.
5. **Missing temperature becomes zero.** `cpuTemp() ?? 0` treats absent macmon, an unsupported architecture, process failure, and malformed output as 0 °C. That is interpreted as cool and can defeat the temperature cutoff rather than reporting “unavailable.” Missing CPU data similarly becomes 0%.

### Medium

6. **Automatic shutoff has no privileged fallback and no retry.** It only tries `sudo -n /usr/bin/pmset -a disablesleep 0`, with `allowPrompt: false`. Without a matching passwordless sudoers rule, auto-off cannot succeed. It does issue a notification on failure, so the initial suspicion that this path was completely silent was **not** confirmed; however, it neither retries nor escalates to an administrator prompt, and notification delivery itself is not checked.
7. **Synchronous subprocesses can stall UI work.** The timer's sampling subprocesses run on a serial background queue, so the original does not simply run all of `top`/`pmset` on the main thread. However, `menuWillOpen`, `refreshIcon`, and toggle-state discovery call `sleepDisabled()` synchronously on the main thread. `run` also has no timeout and reads stdout/stderr sequentially, so a blocked or verbose child can stall its caller.
8. **External process sampling is fragile and expensive.** CPU sampling depends on parsing localized/human-readable `top` output, thermal state on parsing `pmset -g therm`, and power state on parsing `pmset -g`. The original `--sample` took 3.22 seconds. Native CPU, battery/AC, and thermal APIs avoid most of this fragility.
9. **AppleScript strings are not escaped.** `notify` interpolates the title/body directly inside a quoted AppleScript source string. Quotes, backslashes, or line breaks can produce malformed script or alter its meaning. The fixed `0`/`1` power command itself does not accept arbitrary user text, but the general helper is unsafe.
10. **Architecture and optional dependency handling are incomplete.** The original executable is only arm64. `build.sh` hardcodes `/opt/homebrew/bin/macmon`, fails if it is absent, and bundles an arm64-only executable without checking compatibility.
11. **No stale-state recovery.** On a later launch, the original cannot detect a previous owner that crashed, explain why sleep is disabled, or offer safe adoption/restoration.

### Low / completeness

12. No app icon, About UI, MIT license text, build/version presentation, or project/macmon attribution.
13. `Info.plist` is still version 0.1.0 and lacks the requested icon, copyright, and development-localization metadata.
14. The UI is Traditional Chinese only; there is no English localization.
15. There is no automated test suite for cutoff logic, ownership, termination restoration, script escaping, or sudoers generation.
16. There is no release packaging for ZIP/DMG, checksums, or documented Developer ID/notarization flow.

## Design implications for 1.0.0

- Persist an ownership record containing PID and start time, and never automatically disable a state owned by someone else.
- Use a protocol-based power backend with an in-memory test fake. No unit test should invoke a setting-changing `pmset` command.
- Make all power mutations asynchronous and explicit; restore on every feasible termination path, with passwordless sudo followed by an administrator prompt.
- Treat missing sensor readings as unavailable, not safe. Keep CPU/temperature consecutive-sample cutoffs and add thermal, battery, unplug, and timer policies as pure functions.
- Prefer host statistics, IOKit power sources, and `ProcessInfo.thermalState`; keep macmon optional.
- Quote AppleScript values safely, validate the sudoers file with `visudo -cf` before an explicitly user-initiated install, and test generated scripts as strings only.
