# HeatGuard (合蓋不睡)

[繁體中文](README.md) | English | [日本語](README.ja.md) | [한국어](README.ko.md)

HeatGuard is a menu-bar app for macOS. After you turn it on by hand, it stops system sleep so the Mac keeps working with the lid closed. It also watches CPU load, temperature (when available), thermal state, and battery, and restores sleep when a safety condition is reached.

> **Without the passwordless rule**, safety cutoffs such as overheating, CPU load, and low battery cannot restore sleep automatically. Install the rule first, and do not put a running Mac in a bag.

## Requirements

- macOS 13 or later.
- The app is universal: it runs natively on Apple Silicon (arm64) and on Intel (x86_64).
- Temperature is read only on Apple Silicon, through the bundled `macmon`. Intel Macs run the app, but temperature cannot be read there, so **the temperature cutoff does not work on Intel**. The CPU, thermal-state, and battery cutoffs still work.

## First launch (Gatekeeper)

This release is ad-hoc signed and **not notarized by Apple**, so macOS may block the first launch.

1. In Applications, right-click `HeatGuard.app`, choose **Open**, then click **Open** again.
2. If it is still blocked, go to **System Settings → Privacy & Security**, find the HeatGuard message, and click **Open Anyway**.
3. Only if you trust the source, you can also remove the quarantine flag in Terminal: `xattr -dr com.apple.quarantine /Applications/HeatGuard.app`.

## Basic use

- Choose **Keep awake with lid closed** from the menu bar. Choose it again to turn it off.
- Turning on may ask for your administrator password. With the passwordless rule installed (below), turning on and off needs no password.
- **Settings…** holds the safety thresholds, automatic on/off, notifications, and language.

## Safety cutoffs

| Item | Default | Behavior |
| --- | ---: | --- |
| CPU warning | 75% | Warn after 3 consecutive samples over the limit |
| CPU cutoff | 85% | Restore sleep after 3 consecutive samples over the limit |
| Temperature warning | 65°C | Warn after 3 consecutive samples; skipped when unavailable |
| Temperature cutoff | 80°C | Restore sleep after 3 consecutive samples; skipped when unavailable |
| System thermal state | serious / critical | Restore sleep immediately |
| Battery cutoff | 20% or less | On by default; applies only on battery |
| Unplugged cutoff | Off | Optional, in Settings |
| Auto-off timer | Off | Off by default. Choose 15 or 30 minutes, or 1, 2, 4, or 8 hours. Runs only with the complete passwordless rule |

The cutoffs cannot predict hardware temperature or guarantee protection. Before you put a closed Mac in a bag, make sure sleep is back on and the Mac is asleep. Continued operation can cause overheating and drain the battery.

**No automatic resume after a cutoff.** After a safety cutoff or a timer stop, HeatGuard does not turn itself back on. Turn it on again by hand.

Without the passwordless rule, none of the cutoffs above can restore sleep automatically. Turning on by hand shows a warning first: you can install the permission, turn on anyway, or cancel.

## Automatic on and off

In **Settings… → Auto-turn-on**, tick the apps or tools to watch. Automatic turn-on, automatic turn-off, and the auto-off timer all need the full [passwordless rule](#passwordless-rule-optional) (no password for turning on or off). Until it is installed, these settings are greyed out with a hint. At runtime the complete rule is required too: without it, the timer does not start, shows no remaining time, never asks about expiry, and automatic turn-on does not run. Your ticked settings are not changed by this.

- **Turn on when an AI tool is detected running**: when a watched tool runs, HeatGuard turns on automatically, with no password dialog.
- **Turn off after the AI tool exits**: after a watched tool has run during a session and exited, a **10-second prompt** asks whether to keep sleep prevention on or turn it off. This also applies to sessions you started by hand. If no watched tool ran during the session, you are not asked.
  - If you do not choose within 10 seconds, or close the window, sleep prevention is turned off.
  - After you choose to keep it on, the question is asked again only after a watched tool runs and exits once more.
- HeatGuard only changes a session it turned on itself, including one you turned on by hand from the menu. A session another program turned on is never turned off automatically. Once you turn sleep prevention off by hand, the automatic steps stop. Safety cutoffs always take priority.

**When the auto-off timer runs out**, a 10-second prompt asks whether to extend it by 1 or 2 hours, to turn off the auto-off timer for this session, or to turn off sleep prevention. If you do not choose within 10 seconds, or close the window, sleep prevention is turned off. If a watched AI tool is running at that moment, the prompt names it.

Only one prompt is shown at a time. The timer prompt takes priority, and an AI-exit prompt is skipped if the timer prompt is already on screen. A safety cutoff closes any open prompt at once.

- **Automatic turn-on never shows a password prompt.** Without the complete passwordless rule, automatic turn-on is not attempted and no notice is sent.
- **Automatic turn-off never shows a password prompt.** Without the full passwordless rule, the AI-exit prompt does not start. A turn-off that cannot complete (for example after an unanswered timer prompt) is handled as described under "Without the passwordless rule" below.
- Under serious thermal pressure, or when a battery or unplug cutoff would fire immediately, HeatGuard does not turn on automatically and tells you why.
- Command-line tools are matched by process name. If a tool's executable has a different name, add the real name under the custom entries.
- While sleep prevention is on, the auto-off timer runs, and the complete passwordless rule is in place, hovering the menu-bar capybara shows the time left before automatic turn-off.

## Passwordless rule (optional)

`pmset` needs root. To turn sleep prevention on and off without typing a password, HeatGuard can install one sudoers rule. **This step is optional. It runs only after you click it in Settings or the menu and confirm.**

### What the rule contains

Path: `/etc/sudoers.d/heat-guard-off`. One line (`<user>` is your login name):

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

- It allows only these two **exact commands** (turn on and turn off). No wildcards, no extra arguments.
- It grants no other root permission and no other pmset command.
- It is written as `root:wheel`, mode `0440`, and checked with `visudo` before it takes effect. A failed check never overwrites an existing file.

### What installing involves

Clicking **Install…** first shows an explanation with the full rule text and the path. It states:

- that only the two commands above are allowed;
- that installing needs your administrator password **once**;
- what happens without the rule (see below).

Click **Cancel** there and nothing changes. Only **Install** leads to the administrator password dialog.

### What happens without the passwordless rule

| Action | Result |
| --- | --- |
| Turning on or off by hand | An administrator password dialog appears each time |
| Automatic turn-on | Not attempted and no notice; no password dialog |
| Automatic turn-on, auto-off timer, AI-exit prompt | Greyed out in Settings and not active: no countdown, no timer question |
| Automatic turn-off, or a safety cutoff, that cannot finish | Not retried, and no password dialog. The menu shows the reason and a **Restore sleep now…** item. The notification also has that button. |
| Choosing **Restore sleep now…** | Your own action, so the administrator password dialog appears. Sleep is restored after you enter it. |
| Log out, shut down, restart | No dialog. If restoring fails, HeatGuard asks again at the next launch. |

### Upgrading and removing

- Removing: click **Remove…** in Settings (you are asked to confirm), or run `sudo rm /etc/sudoers.d/heat-guard-off` in Terminal. Deleting the app does not remove the system rule.
- The 1.1.1 rule allowed only turning off. In Settings you can **upgrade** it; this rewrites the same file, so nothing has to be deleted first.

## Updates

- **Check by hand**: Settings → General, click the update icon next to “Check for updates automatically”.
- **Automatic check**: at most once a day by default (you can turn it off in Settings). When a newer version exists you get one notification per version; clicking it opens the release page.
- **Update in the app**: when a newer version is found, choose **Download and Update Now** in the manual check or the alert. HeatGuard downloads the release ZIP, checks it against `SHA256SUMS.txt`, verifies the app's version and signature, then replaces the current app and restarts after you confirm.
- Turn off sleep prevention before updating; the update is refused while it is on.
- The automatic notification only opens the release page. Upgrading from 1.1.3 to 1.1.4 is manual, because 1.1.3 does not have this feature.
- To be notified of new releases on GitHub: click **Watch** → **Custom** → tick **Releases**.

Downloads: [GitHub Releases](https://github.com/IaMuSC/HeatGuard/releases)

## Charity donation

The menu item **Donate to charity: Homeless Taiwan (芒草心)** opens the official site of [芒草心慈善協會 Homeless Taiwan](https://www.homelesstaiwan.org/) in your default browser.

- HeatGuard only contains this link. It **collects no money, handles no donations, and does not know who donates**.
- Donations are made directly on that organization's website, following its instructions.

## Privacy

HeatGuard collects no personal data. The only network connection is the update check: by default it reads the latest release information from GitHub at most once a day. You can turn this off in Settings. With it off, the connection happens only when you click the update icon in Settings.

## Crash recovery (optional)

If HeatGuard crashes or is force-quit, sleep can stay off. You can install the crash-recovery agent from the source folder with `bash scripts/install-watchdog.sh` (no password needed). Every 60 seconds it checks whether HeatGuard is gone while a record that holds sleep remains, and then tries to restore sleep. Restoring sleep needs the passwordless rule. The ZIP and DMG do not include this script; download the source first.

## AI tools

Instructions for AI agents are in `skills/heatguard-agent/SKILL.md`. They cover installing, checking, removing, and testing, and state that an agent must not turn sleep on or install the permission for you.

## Uninstalling

1. In the menu, turn off sleep prevention and turn off launch at login.
2. If you have the source: in the source folder, run `sudo bash scripts/uninstall.sh`. It restores sleep first, then removes the passwordless rule and the crash-recovery agent.
3. If you installed the crash-recovery agent but do not have the source:

   ```bash
   launchctl bootout gui/$(id -u)/com.heatguard.watchdog
   rm ~/Library/LaunchAgents/com.heatguard.watchdog.plist
   rm ~/Library/Application\ Support/HeatGuard/heatguard-watchdog.sh
   ```

4. Move `HeatGuard.app` to the Trash.

## Build from source

You need the Xcode Command Line Tools, Swift, `lipo`, `codesign`, `python3`, and the macOS SDK. No Xcode project or external package is used.

```sh
./Tests/run-tests.sh
./build.sh
./release.sh
```

`build.sh` builds an arm64 and x86_64 universal app into a new directory under `build/`. `release.sh` produces the ZIP, DMG, `SHA256SUMS.txt`, and `heatguard.rb`, and refuses to overwrite existing release files. `macmon` is bundled only when an arm64 build is found on the build machine.

## License and acknowledgements

- License: [MIT License](LICENSE).
- Temperature reading uses [macmon](https://github.com/vladkens/macmon) (MIT). See `THIRD_PARTY_NOTICES.md`.

## FAQ

**Why does it need an administrator password?** Changing system-wide sleep settings requires root. HeatGuard does not turn sleep prevention on during installation or launch.

**Can I authorize with Touch ID?** This version has no Touch ID feature. The administrator dialog is shown by macOS; whether it offers Touch ID depends on macOS.

**Why is temperature unavailable?** Temperature needs Apple Silicon and the bundled `macmon`. On Intel Macs the temperature cutoff does not work; the other features are unaffected.

**What if an automatic turn-off fails?** The menu shows the reason. Choose **Restore sleep now…** and enter your administrator password once. You can also install the passwordless rule, after which automatic turn-off needs no password.

**Does HeatGuard keep my Mac awake without my knowledge?** Sleep is disabled only when you turn it on, or when a watched app or tool is running and automatic turn-on is enabled. The menu bar and the optional desktop capybara always show the current state.
