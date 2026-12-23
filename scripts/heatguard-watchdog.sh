#!/bin/bash
# Crash recovery for HeatGuard. Run by a launchd agent every 60 seconds (see
# scripts/install-watchdog.sh). If HeatGuard wrote an ownership record (meaning
# it disabled sleep) but the process is gone, it restores normal sleep.
#
# A normal quit already restores sleep and removes the record, so this only
# acts after a crash, a force quit, or a logout that skipped the normal path.
# While HeatGuard is running, this script does nothing: the app's own timer and
# safety rules stay in charge.
#
# Test without changing anything:
#   HG_WATCHDOG_DRY_RUN=1 HG_STATE_FILE=/path/to/state.json bash scripts/heatguard-watchdog.sh
set -u

STATE="${HG_STATE_FILE:-$HOME/Library/Application Support/HeatGuard/state.json}"
LOG="$HOME/Library/Logs/HeatGuard-watchdog.log"
DRY_RUN="${HG_WATCHDOG_DRY_RUN:-0}"

log() {
  [[ "$DRY_RUN" == "1" ]] && { echo "$*"; return; }
  mkdir -p "$(dirname "$LOG")"
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

# No record means HeatGuard does not hold sleep. Nothing to do.
[[ -f "$STATE" ]] || exit 0

PID="$(sed -n 's/.*"pid" *: *\([0-9][0-9]*\).*/\1/p' "$STATE" | head -n 1)"
if [[ -z "$PID" ]]; then
  log "state file has no pid; leaving it for the app to review"
  exit 0
fi

# A live PID that belongs to HeatGuard means the app is still running and owns
# the timer. The name check guards against PID reuse by another program.
if COMM="$(ps -p "$PID" -o comm= 2>/dev/null)" && [[ "$COMM" == *HeatGuard* ]]; then
  # Records from the current app carry processStartTime. If the PID now belongs
  # to a HeatGuard that started at a different time, the PID was reused and this
  # record belongs to a dead session.
  REC_START="$(sed -n 's/.*"processStartTime" *: *\([0-9][0-9.]*\).*/\1/p' "$STATE" | head -n 1)"
  REC_EPOCH="${REC_START%%.*}"
  # Old records (no processStartTime, or 0) keep the PID + name check.
  if [[ -z "$REC_EPOCH" || "$REC_EPOCH" == "0" ]]; then
    exit 0
  fi
  # ps lstart has 1-second resolution and local time, so compare whole seconds
  # with a 2-second tolerance.
  LIVE_START="$(ps -p "$PID" -o lstart= 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//')"
  LIVE_EPOCH="$(date -j -f '%a %b %d %T %Y' "$LIVE_START" +%s 2>/dev/null || true)"
  # If the live start time cannot be read, do nothing, as before.
  [[ -n "$LIVE_EPOCH" ]] || exit 0
  DIFF=$(( LIVE_EPOCH > REC_EPOCH ? LIVE_EPOCH - REC_EPOCH : REC_EPOCH - LIVE_EPOCH ))
  if (( DIFF <= 2 )); then
    exit 0
  fi
  REASON="PID $PID was reused (start time differs by ${DIFF}s)"
else
  REASON="HeatGuard (pid $PID) is not running"
fi

log "$REASON, but the ownership record exists; restoring sleep"

if [[ "$DRY_RUN" == "1" ]]; then
  echo "would run: sudo -n /usr/bin/pmset -a disablesleep 0 and remove $STATE"
  exit 0
fi

# sudo -n never prompts. If the passwordless rule is missing, this fails and the
# record stays, so the next run (or the app at its next launch) can retry.
if sudo -n /usr/bin/pmset -a disablesleep 0; then
  rm -f "$STATE"
  log "restored sleep and removed the ownership record"
else
  log "could not restore sleep without a password; record kept, will retry"
fi
exit 0
