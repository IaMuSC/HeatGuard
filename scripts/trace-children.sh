#!/bin/bash
# Trace child processes of a running HeatGuard instance by polling `ps`.
# Usage: trace-children.sh <path-to-app-bundle> <seconds>
# Samples every 20ms so short-lived children (pmset, stat, visudo, macmon) are
# caught. Prints each child once with the time it was observed and a total.
set -uo pipefail
APP_SRC="${1:?app bundle}"
DURATION="${2:-40}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
RUN_DIR="$ROOT/measure/trace-$STAMP"
mkdir -p "$RUN_DIR"
cp -R "$APP_SRC" "$RUN_DIR/HeatGuard.app"
APP="$RUN_DIR/HeatGuard.app"
BIN="$APP/Contents/MacOS/HeatGuard"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

python3 - "$APP" "$BIN" "$DURATION" <<'PY'
import subprocess, sys, time, os
app, bindir, dur = sys.argv[1], sys.argv[2], int(sys.argv[3])
subprocess.run(["open", "-n", app])
t0 = time.time()
pid = None
while time.time() - t0 < 5:
    out = subprocess.run(["pgrep", "-f", bindir], capture_output=True, text=True).stdout.split()
    if out:
        pid = out[0]; break
    time.sleep(0.02)
print("pid=%s" % pid)
seen = {}
count = 0
while time.time() - t0 < dur:
    ps = subprocess.run(["ps", "-axo", "pid=,ppid=,comm="], capture_output=True, text=True).stdout
    for line in ps.splitlines():
        parts = line.strip().split(None, 2)
        if len(parts) < 3:
            continue
        cpid, ppid, comm = parts
        if ppid != pid:
            continue
        base = os.path.basename(comm.strip())
        if base not in seen:
            seen[base] = int(time.time() - t0)
            print("t=%3ds child %s" % (seen[base], base))
        count += 1
    time.sleep(0.02)
print("total children=%d unique=%d" % (count, len(seen)))
subprocess.run(["kill", pid])
PY
echo "--- scratch dir kept at $RUN_DIR ---"