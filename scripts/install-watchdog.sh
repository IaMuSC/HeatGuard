#!/bin/bash
# Installs the HeatGuard crash-recovery agent for the current user. It needs no
# password. It runs scripts/heatguard-watchdog.sh every 60 seconds; the script
# exits at once unless HeatGuard left an ownership record without a running app.
# Remove it with: sudo bash scripts/uninstall.sh
set -euo pipefail

LABEL="com.heatguard.watchdog"
SUPPORT="$HOME/Library/Application Support/HeatGuard"
SCRIPT_DEST="$SUPPORT/heatguard-watchdog.sh"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SRC="$(cd "$(dirname "$0")" && pwd)/heatguard-watchdog.sh"

if [[ "$(id -u)" -eq 0 ]]; then
  echo "Run this as your own user, not with sudo." >&2
  exit 1
fi

mkdir -p "$SUPPORT" "$HOME/Library/LaunchAgents"
# Copy the script out of the repo so the agent keeps working if the repo moves.
cp "$SRC" "$SCRIPT_DEST"
chmod 0755 "$SCRIPT_DEST"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$SCRIPT_DEST</string>
  </array>
  <key>StartInterval</key>
  <integer>60</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>ProcessType</key>
  <string>Background</string>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$PLIST"
echo "Installed $LABEL. Check it with: launchctl print gui/$UID_NUM/$LABEL | head -5"
