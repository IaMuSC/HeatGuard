#!/bin/bash
# Measure HeatGuard memory/CPU. Usage: measure-memory.sh <path-to-app-bundle> <seconds>
# Copies the app to a scratch dir and launches the COPY. Never touches ~/Applications.
set -uo pipefail
APP_SRC="${1:?app bundle}"
DURATION="${2:-120}"
STAMP="$(date +%Y%m%d-%H%M%S)"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUN_DIR="$ROOT/measure/run-$STAMP"
mkdir -p "$RUN_DIR"
cp -R "$APP_SRC" "$RUN_DIR/HeatGuard.app"
APP="$RUN_DIR/HeatGuard.app"
BIN="$APP/Contents/MacOS/HeatGuard"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

echo "--- selftest (no GUI) wall time $(date +%T) ---"
/usr/bin/time -p "$BIN" --selftest >/dev/null 2>"$RUN_DIR/time.txt" || true
grep -E 'real|user|sys' "$RUN_DIR/time.txt" || true

echo "--- startup (LaunchServices openApplication -> didFinishLaunching) ---"
"$ROOT/scripts/launch-time" "$APP" 2>/dev/null || true
/bin/sleep 1

echo "--- launch GUI copy for ${DURATION}s ---"
open -n "$APP" >/dev/null 2>&1
PID=""
for _ in $(seq 1 60); do
  PID=$(pgrep -f "measure/run-$STAMP/HeatGuard.app/Contents/MacOS/HeatGuard" | head -1 || true)
  [[ -n "$PID" ]] && break
  /bin/sleep 0.1
done
if [[ -z "$PID" ]]; then echo "FAILED to launch copy"; exit 1; fi
echo "pid=$PID app=$APP"
/bin/sleep 10
python3 - "$PID" "$DURATION" "$RUN_DIR" <<'PY'
import subprocess, sys, time
pid, dur, outdir = sys.argv[1], int(sys.argv[2]), sys.argv[3]
rows = []
start = time.time()
while time.time() - start < dur:
    ps = subprocess.run(["ps", "-o", "rss=,time=", "-p", pid], capture_output=True, text=True).stdout.split()
    if not ps:
        print("PROCESS EXITED"); break
    foot = subprocess.run(["/usr/bin/footprint", "-p", pid], capture_output=True, text=True).stdout
    header = next((l for l in foot.splitlines() if "Footprint:" in l), "")
    peak = next((l for l in foot.splitlines() if "phys_footprint_peak" in foot), "")
    peak_line = [l for l in foot.splitlines() if "phys_footprint_peak" in l]
    phys = header.split("Footprint:")[-1].strip() if header else "?"
    peak = peak_line[-1].split("=")[-1].strip() if peak_line else "?"
    nthr = subprocess.run(["ps", "-M", "-p", pid], capture_output=True, text=True).stdout
    row = "t=%4ds rss_kib=%s cpu_time=%s footprint=%s peak=%s threads=%d" % (
        int(time.time()-start), ps[0], ps[1], phys, peak, len([l for l in nthr.splitlines()[1:] if l.strip()]))
    rows.append(row); print(row)
    time.sleep(2)
open(outdir + "/samples.txt", "w").write("\n".join(rows) + "\n")
PY
echo "--- binary ---"
ls -l "$BIN"; lipo -info "$BIN"
echo "--- scratch dir kept at $RUN_DIR ---"