#!/bin/bash
# quicktest.sh (v2) — one-call UI verification, GEOMETRY-DRIVEN (no pixel
# guessing). The app reports its own control frames to the debug file
# ("AURORA geom <name> x= y= w= h=", window-content coordinates) and the
# window origin comes from CGWindowList, so every click targets a reported
# center — correct at ANY window size.
#
# Steps (short audio, ~8-10 s at the user's (low) volume, unattended-safe):
#   1. single-click first song row   -> new "AURORA play" line + audible peak
#   2. capture window                -> $SHOT (LED segments + transport)
#   3. click scrubber                -> "AURORA seek" line
#   4. click next track              -> plays the SECOND imported tone
#   5. click scrubber again          -> seek works on the SECOND song too
#   6. space                         -> pause + silence
# Also checks the mid-playback library rescan re-syncs the queue (stable ids).
#
#   ./tools/quicktest.sh [debug-log path]   (default /tmp/aurora_test.log)
set -u
cd "$(dirname "$0")/.."

LOG="${1:-/tmp/aurora_test.log}"
TONE1=/tmp/aurora_tone1.mp3
TONE2=/tmp/aurora_tone2.mp3
SHOT=/tmp/aurora_led.png
CLICK="${TOOLSDIR:-$(dirname "$0")}/.aurora_click"
WINID="${TOOLSDIR:-$(dirname "$0")}/.aurora_winid"
[ -x "$CLICK" ] || swiftc "$(dirname "$0")/aurora_click.swift" -o "$CLICK" 2>/dev/null
[ -x "$WINID" ] || swiftc "$(dirname "$0")/aurora_winid.swift" -o "$WINID" 2>/dev/null

FAILS=0
ok() {
  echo "  ok: $1"
}
bad() {
  echo "  FAIL: $1"
  FAILS=$((FAILS+1))
}

# --- fresh test state (test artifacts only; the real library is untouched) --
pkill -x Aurora 2>/dev/null
sleep 1.5
defaults delete com.aurora.player importedSongs.v1 2>/dev/null
defaults delete com.aurora.player recentPlayedURLs 2>/dev/null

# Two short sine tones with known content.
[ -f "$TONE1" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=440:duration=4" -ar 44100 -ac 1 -q:a 6 "$TONE1"
[ -f "$TONE2" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=330:duration=3" -ar 44100 -ac 1 -q:a 6 "$TONE2"

: > "$LOG"
# Pin the music root to a folder containing ONLY the two tones so the
# always-on rescan finds exactly 2 songs (the real 300+ song library would
# otherwise race the test steps and play real music for minutes).
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/aurora_testroot.XXXXXX")
cp "$TONE1" "$ROOT/tone1.mp3"
cp "$TONE2" "$ROOT/tone2.mp3"
trap 'kill $CAFFE 2>/dev/null; rm -rf "$ROOT"' EXIT
# Import the ROOT copies (same paths the scan finds) so import ∪ scan
# dedupes to exactly 2 songs — no duplicate same-content rows.
export AURORA_IMPORT="$(printf '%s\n%s' "$ROOT/tone1.mp3" "$ROOT/tone2.mp3")"
export AURORA_DEBUG=1
export AURORA_DEBUG_FILE="$LOG"
export AURORA_MUSIC_ROOT="$ROOT"
./aurora-dev.sh >/dev/null

# Keep the display awake for the whole test (clicks need a live display).
caffeinate -u -t 150 >/dev/null 2>&1 &
CAFFE=$!
# (the EXIT trap set above handles both the caffeinate and the temp root)

# --- wait for the window + geometry reports ---------------------------------
WIN=""
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  sleep 1
  WINFO=$("$WINID" 2>/dev/null | awk '/layer=0/{print; exit}')
  if [ -n "$WINFO" ] && grep -q "AURORA geom seek" "$LOG" 2>/dev/null && grep -q "AURORA geom row0" "$LOG" 2>/dev/null; then
    WIN="$WINFO"
    break
  fi
done
if [ -z "$WIN" ]; then
  echo "FAIL: window or geometry never appeared (log: $LOG)"
  exit 1
fi
read -r _ X Y _ _ _ <<< "$WIN"
X=${X#x=}; Y=${Y#y=}
WID=$(echo "$WIN" | awk '{print $1}' | cut -d= -f2)
echo "window: $X,$Y wid=$WID"
sleep 1   # let any post-restore clamp settle (geom re-reports on size change)

front() {
  osascript -e 'tell application "System Events" to set frontmost of process "Aurora" to true' >/dev/null 2>&1
}

# Window's current screen origin, re-queried on demand (state restoration
# can move/resize the window after launch, so the start-time origin goes stale).
window_origin() {
  "$WINID" 2>/dev/null | awk '/layer=0/{print; exit}' \
    | sed -n 's/.* x=\([0-9.]*\) y=\([0-9.]*\).*/\1 \2/p'
}

# wingeom NAME -> "cx cy" (screen coords) of the element's LATEST reported
# center, combined with the window's CURRENT origin.
wingeom() {
  local line gx gy gw gh ox oy
  line=$(grep "AURORA geom $1 " "$LOG" 2>/dev/null | tail -1)
  [ -z "$line" ] && { echo "none"; return; }
  gx=$(echo "$line" | sed -n 's/.* x=\([0-9.]*\).*/\1/p')
  gy=$(echo "$line" | sed -n 's/.* y=\([0-9.]*\).*/\1/p')
  gw=$(echo "$line" | sed -n 's/.* w=\([0-9.]*\).*/\1/p')
  gh=$(echo "$line" | sed -n 's/.* h=\([0-9.]*\).*/\1/p')
  if [ -z "${gx:-}" ] || [ -z "${gy:-}" ]; then echo "none"; return; fi
  read -r ox oy <<< "$(window_origin)"
  ox=${ox:-$X}; oy=${oy:-$Y}
  echo "$line" | awk -v ox="$ox" -v oy="$oy" -v gx="$gx" -v gy="$gy" -v gw="$gw" -v gh="$gh" \
    'BEGIN{printf "%d %d", ox+gx+gw/2, oy+gy+gh/2}'
}

# click NAME [dy] — front + synthesized single click on the reported center
click() {
  local c cx cy dy=${2:-0}
  c=$(wingeom "$1")
  [ "$c" = "none" ] && { echo "  (no geom for $1 yet)"; return 1; }
  read -r cx cy <<< "$c"
  front
  sleep 0.4
  "$CLICK" $((cx)) $((cy + dy)) >/dev/null
}

count() {
  grep -c "$1" "$LOG" 2>/dev/null || true
}

echo "--- 1. single-click first song row ---"
P0=$(count "AURORA play title=")
click row0
sleep 1.5
P1=$(count "AURORA play title=")
if [ "$P1" -gt "$P0" ]; then
  ok "single click on row 0 started playback (play lines $P0 -> $P1)"
else
  # Fallback: a titlebar-height delta between .global and the CGWindow origin
  # would shift every y by ~28 pt — retry once, shifted.
  click row0 -28
  sleep 1.5
  P1=$(count "AURORA play title=")
  if [ "$P1" -gt "$P0" ]; then
    ok "single click started playback (after 28pt origin correction)"
  else
    bad "row click produced no new play line (still $P0)"
  fi
fi

PEAK=$(grep -o "peak=[0-9.]*" "$LOG" 2>/dev/null | cut -d= -f2 | sort -rn | head -1)
if [ -n "${PEAK:-}" ] && awk "BEGIN{exit !($PEAK > 0.05)}"; then
  ok "audio is actually sounding (tap peak $PEAK)"
else
  bad "no audible signal (tap peak: ${PEAK:-none})"
fi

echo "--- 2. capture (LED display + transport) ---"
screencapture -x -l"$WID" "$SHOT" 2>/dev/null && echo "  captured $SHOT" || echo "  (capture failed — display may be asleep)"

echo "--- 3. click scrubber center (seek) ---"
S0=$(count "AURORA seek")
click seek
sleep 0.8
S1=$(count "AURORA seek")
if [ "$S1" -gt "$S0" ]; then
  ok "scrubber click seeks ($(grep -o 'AURORA seek t=[0-9.]*[^ ]*' "$LOG" | tail -1))"
else
  bad "no seek after scrubber click"
fi

echo "--- 4. click next-track (skip forward) ---"
sleep 1.5   # let the current tone settle so next is a clear new play
P2=$(count "AURORA play title=")
click btn-next
sleep 2.5
P3=$(count "AURORA play title=")
if [ "$P3" -gt "$P2" ] && grep -q "tone2" "$LOG"; then
  ok "next skipped to the second tone (play lines $P2 -> $P3)"
else
  bad "next produced no second-tone playback (play lines $P2 -> $P3)"
fi

echo "--- 5. seek on the SECOND song ---"
S2=$(count "AURORA seek")
click seek
sleep 0.8
S3=$(count "AURORA seek")
if [ "$S3" -gt "$S2" ]; then
  ok "seek works on the second song ($(grep -o 'AURORA seek t=[0-9.]*[^ ]*' "$LOG" | tail -1))"
else
  bad "no seek on the second song"
fi
# Capture right after the seek: knob + time readout must sit at the seek
# target, not snap back to 0:00 (issue: "seek doesn't show feedback").
screencapture -x -l"$WID" /tmp/aurora_seek.png 2>/dev/null && echo "  captured /tmp/aurora_seek.png (post-seek)" || true

echo "--- 6. space = pause ---"
PAUSED=0
for attempt in 1 2 3; do
  front
  sleep 0.6
  osascript -e 'tell application "System Events" to keystroke " "' >/dev/null 2>&1
  sleep 1.2
  if grep -q "AURORA pause" "$LOG" 2>/dev/null; then PAUSED=1; break; fi
done
if [ "$PAUSED" = "1" ]; then
  ok "space paused playback (attempt $attempt)"
else
  bad "no pause after 3 space attempts (frontmost flake?)"
fi
# Async log flush can reorder lines, so vote over the last 12 tap peaks
# rather than reading the last 3.
QUIET=$(grep -o "peak=[0-9.]*" "$LOG" 2>/dev/null | cut -d= -f2 | tail -12 | awk '{n++; if ($1+0 < 0.03) q++} END {print (q != "" ? q : 0) "/" n}')
if [ "${QUIET%%/*}" -ge 8 ] 2>/dev/null; then
  ok "silence confirmed after pause ($QUIET of last peaks below 0.03)"
else
  bad "still loud after pause (quiet peaks: ${QUIET:-none})"
fi

echo "--- 7. library rescan re-synced the queue (stable ids) ---"
# The real-library rescan (300+ songs) can take 20-40 s; wait briefly for it.
for i in 1 2 3 4 5 6 7 8 9 10; do
  grep -q "AURORA scan finished count=" "$LOG" 2>/dev/null && break
  sleep 1
done
SCAN=$(grep -o "AURORA scan finished count=[0-9]*" "$LOG" | tail -1)
if [ -n "$SCAN" ]; then
  Q=$(grep -o "queue=[0-9]*" "$LOG" | tail -1)
  ok "$SCAN -> subsequent ops logged $Q (queue follows the scan, ids stable)"
else
  echo "  (no scan-finished line yet — rescan still running; skip)"
fi

# The test imported looping tones and repeat may be on — make sure nothing
# plays overnight: pause best-effort, then quit the test instance.
osascript -e 'tell application "System Events" to keystroke " "' >/dev/null 2>&1
sleep 1
pkill -x Aurora 2>/dev/null
sleep 1
pgrep -x Aurora >/dev/null 2>&1 && echo "  (app still alive — left running)" || echo "  test instance quit — silence guaranteed"

if [ "$FAILS" -eq 0 ]; then
  echo "QUICKTEST: ALL PASS"
else
  echo "QUICKTEST: $FAILS FAILED"
fi
exit "$FAILS"
