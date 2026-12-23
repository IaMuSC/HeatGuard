#!/bin/bash
# Removes the passwordless sudoers rule that HeatGuard installs, after first
# restoring normal sleep so the Mac is not left unable to sleep.
# Run it with: sudo bash scripts/uninstall.sh   (or from a Terminal you trust)
# To remove only the app, drag HeatGuard.app to the Trash as usual.
set -euo pipefail

RULE="/etc/sudoers.d/heat-guard-off"
MARKER='NOPASSWD: /usr/bin/pmset -a disablesleep'

if [[ "$(id -u)" -ne 0 ]]; then
  echo "This script must run as root: sudo bash scripts/uninstall.sh" >&2
  exit 1
fi

# Restore normal sleep first, while the rule still exists, so nothing is left
# in the disabled state after the rule is gone.
# Read the state into a variable first: a failed read must stop the script here,
# not look like "sleep is normal" and continue to remove the rule.
STATE="$(/usr/bin/pmset -g)" || { echo "Could not read the sleep state with pmset -g. Nothing was removed." >&2; exit 1; }
if printf '%s\n' "$STATE" | grep -q 'SleepDisabled[[:space:]]*1'; then
  /usr/bin/pmset -a disablesleep 0
  echo "Restored normal sleep (SleepDisabled 0)."
fi

# A missing rule is reported, not fatal: the crash-recovery agent below must
# still be removed.
if [[ ! -e "$RULE" ]]; then
  echo "No rule at $RULE; nothing to remove."
elif ! grep -q "$MARKER" "$RULE"; then
  # Refuse to delete a file that is not HeatGuard's rule.
  echo "Refusing to remove $RULE: it is not a HeatGuard rule." >&2
  exit 1
else
  rm -f "$RULE"
  echo "Removed $RULE."
fi

# Remove the crash-recovery agent for the user who ran sudo. It is a per-user
# agent, so it has to be unloaded from that user's session.
if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
  USER_UID="$(id -u "$SUDO_USER")"
  # dscl prints "NFSHomeDirectory: /path". Strip the key instead of splitting on
  # spaces, so a home path that contains spaces stays whole.
  USER_HOME="$(dscl . -read "/Users/$SUDO_USER" NFSHomeDirectory 2>/dev/null \
    | sed -n 's/^NFSHomeDirectory: //p' | head -n 1)"
  launchctl bootout "gui/$USER_UID/com.heatguard.watchdog" 2>/dev/null || true
  if [[ -n "$USER_HOME" && "$USER_HOME" == /* ]]; then
    rm -f "$USER_HOME/Library/LaunchAgents/com.heatguard.watchdog.plist"
    rm -f "$USER_HOME/Library/Application Support/HeatGuard/heatguard-watchdog.sh"
  else
    echo "Could not read the home folder of $SUDO_USER; delete its agent files by hand." >&2
  fi
  echo "Removed the crash-recovery agent for $SUDO_USER."
fi
