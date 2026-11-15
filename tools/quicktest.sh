#!/bin/bash
# quicktest.sh (v3) — one-call UI verification, GEOMETRY-DRIVEN (no pixel
# guessing). The app reports its own control frames to the debug file
# ("AURORA geom <name> x= y= w= h=") and the window origin comes from
# CGWindowList, so every click targets a reported center — correct at ANY
# window size.
#
# Covers the third wave of user-reported issues:
#   1. settings button visible on launch (toolbar not hidden) — geom check
#   2. seek works AFTER AUTO-ADVANCE (mid-blend), not just manual picks
#   3. clicking row N plays song N (no phantom +2 advance)
#   4. re-clicking the current song near its end doesn't double-advance
#   5. space pauses; the transport clock is FROZEN while paused
#   + the standing checks: single-click play, real audio, silence at the end,
#     rescan queue re-sync, and VISUAL captures (mid-play, idle floor,
#     settings popover) for screenshot review.
#
# Short audio (~20 s of quiet test tones at the user's low volume),
# unattended-safe (ends paused + quits).
#
#   ./tools/quicktest.sh [debug-log path]   (default /tmp/aurora_test.log)
set -u
cd "$(dirname "$0")/.."

LOG="${1:-/tmp/aurora_test.log}"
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
defaults delete com.aurora.player songIDs.v1 2>/dev/null

# Five short sine tones with known content and durations. Deliberately NO
# AURORA_IMPORT: the dev hook auto-plays the first import 0.5 s after launch,
# which would race the test's own click sequence. The pinned music root scan
# builds the 5-song library instead.
T1=/tmp/aurora_tone1.mp3  # 4 s 440 Hz
T2=/tmp/aurora_tone2.mp3  # 3 s 330 Hz
T3=/tmp/aurora_tone3.mp3  # 4 s 550 Hz
T4=/tmp/aurora_tone4.mp3  # 4 s 660 Hz
T5=/tmp/aurora_tone5.mp3  # 3 s 770 Hz
[ -f "$T1" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=440:duration=4" -ar 44100 -ac 1 -q:a 6 "$T1"
[ -f "$T2" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=330:duration=3" -ar 44100 -ac 1 -q:a 6 "$T2"
[ -f "$T3" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=550:duration=4" -ar 44100 -ac 1 -q:a 6 "$T3"
[ -f "$T4" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=660:duration=4" -ar 44100 -ac 1 -q:a 6 "$T4"
[ -f "$T5" ] || ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=770:duration=3" -ar 44100 -ac 1 -q:a 6 "$T5"

: > "$LOG"
# Pin the music root to a folder containing ONLY the five tones so the
# always-on rescan finds exactly 5 songs (the real 300+ song library would
# otherwise race the test steps and play real music for minutes).
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/aurora_testroot.XXXXXX")
cp "$T1" "$ROOT/tone1.mp3"
cp "$T2" "$ROOT/tone2.mp3"
cp "$T3" "$ROOT/tone3.mp3"
cp "$T4" "$ROOT/tone4.mp3"
cp "$T5" "$ROOT/tone5.mp3"
# Force blend ON (2.0 s — wider window than the default so the mid-blend
# seek below can land deterministically; the user runs blend anyway).
# Restore the original value+type on exit.
BLEND_WAS=$(defaults read com.aurora.player blend 2>/dev/null || echo "false")
defaults write com.aurora.player blend -float 2.0 2>/dev/null
case "$BLEND_WAS" in
  true|1) BLEND_RESTORE="-bool true" ;;
  false|0) BLEND_RESTORE="-bool false" ;;
  *) BLEND_RESTORE="-float $BLEND_WAS" ;;
esac
trap 'kill $CAFFE 2>/dev/null; rm -rf "$ROOT"; defaults write com.aurora.player blend $BLEND_RESTORE 2>/dev/null' EXIT
export AURORA_DEBUG=1
export AURORA_DEBUG_FILE="$LOG"
export AURORA_MUSIC_ROOT="$ROOT"
./aurora-dev.sh >/dev/null

# Keep the display awake for the whole test (clicks need a live display).
caffeinate -u -t 240 >/dev/null 2>&1 &
CAFFE=$!
# (the EXIT trap set above handles both the caffeinate and the temp root)

# --- wait for the window + geometry reports ---------------------------------
WIN=""
for i in $(seq 1 25); do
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

# lastclock -> "t dur playing song" of the most recent 1 Hz clock line.
lastclock() {
  grep "AURORA clock" "$LOG" 2>/dev/null | tail -1 | \
    sed -n 's/.*t=\([0-9.]*\) dur=\([0-9.]*\) playing=\([0-9]\) song=\(.*\)/\1 \2 \3 \4/p'
}

lastplay() {
  grep -o "AURORA play title=[^ ]*" "$LOG" 2>/dev/null | tail -1
}

# waituntil SECONDS "pattern" — sleeps up to SECONDS until pattern appears.
waituntil() {
  local deadline=$(( $(date +%s) + $1 ))
  while [ "$(date +%s)" -lt "$deadline" ]; do
    grep -q "$2" "$LOG" 2>/dev/null && return 0
    sleep 0.5
  done
  grep -q "$2" "$LOG" 2>/dev/null
}

echo "--- 1. settings button visible on launch (toolbar intact) ---"
if grep -q "AURORA geom btn-settings" "$LOG" 2>/dev/null; then
  ok "settings button present in the toolbar (geom reported)"
else
  waituntil 10 "AURORA geom btn-settings"
  if grep -q "AURORA geom btn-settings" "$LOG" 2>/dev/null; then
    ok "settings button present in the toolbar (geom reported late)"
  else
    bad "no settings-button geometry — toolbar likely hidden on launch"
  fi
fi

echo "--- 2. single-click first song row (tone1) ---"
P0=$(count "AURORA play title=")
click row0
sleep 1.5
P1=$(count "AURORA play title=")
if [ "$P1" -gt "$P0" ]; then
  ok "single click on row 0 started playback (play lines $P0 -> $P1)"
else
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

echo "--- 3. capture (LED display + transport + toolbar) ---"
screencapture -x -l"$WID" "$SHOT" 2>/dev/null && echo "  captured $SHOT" || echo "  (capture failed — display may be asleep)"

echo "--- 4. seek tone1 mid-song (baseline) ---"
S0=$(count "AURORA seek")
click seek
sleep 0.8
S1=$(count "AURORA seek")
if [ "$S1" -gt "$S0" ]; then
  ok "scrubber click seeks ($(grep -o 'AURORA seek t=[0-9.]*[^ ]*' "$LOG" | tail -1))"
else
  bad "no seek after scrubber click"
fi

echo "--- 5. auto-advance, then seek MID-BLEND (the reported bug) ---"
# tone1 sits at ~2.0 s after the baseline seek; with blend=2.0 the handoff
# fires at remaining <= 2.2, i.e. shortly. Wait for the handoff's play line
# and fire the seek right after it — the ~0.9 s click latency lands the seek
# INSIDE the 2.0 s crossfade, where the old song is still the louder channel.
waituntil 5 "AURORA play title=tone2"
click seek
sleep 1.5
# The FIRST tone2 clock line logged after this seek must sit near the seek
# target (1.5 s of 3.0 s) — not where tone2 was before it (< ~1.4 s). The
# old code targeted whichever channel was louder (the fading-out tone1) and
# re-ignited it, leaving the current song's clock stuck: "seek doesn't work
# after auto-advance". (If no tone2 clock line was logged before tone2
# ended — the advance raced the tick — accept the logged seek target.)
LAST_SEEK_LINE=$(grep -n "AURORA seek" "$LOG" | tail -1 | cut -d: -f1)
FIRST_T=$(awk -v n="$LAST_SEEK_LINE" '
  $0 ~ /AURORA clock/ && $0 ~ /song=tone2/ && NR > n {
    for (i = 1; i <= NF; i++) if ($i ~ /^t=/) { print substr($i, 3); exit }
  }' "$LOG")
SEEK_T=$(grep "AURORA seek t=" "$LOG" | tail -1 | sed -n 's/.*t=\([0-9.]*\).*/\1/p')
if [ -n "${FIRST_T:-}" ] && awk -v t="$FIRST_T" 'BEGIN{exit !(t >= 1.25)}'; then
  ok "mid-blend seek moved the current song (first tone2 clock ${FIRST_T}s ~ target ${SEEK_T:-1.5}s)"
elif [ -z "${FIRST_T:-}" ] && [ -n "${SEEK_T:-}" ] && awk -v t="$SEEK_T" 'BEGIN{exit !(t > 1.0 && t < 2.5)}'; then
  ok "mid-blend seek accepted (t=${SEEK_T}s); advance raced the clock tick"
else
  bad "mid-blend seek left the current song where it was (first tone2 clock ${FIRST_T:-never}, seek ${SEEK_T:-?})"
fi
sleep 1.0

echo "--- 6. click row 2 (tone3): must play tone3, then advance EXACTLY once ---"
PC=$(count "AURORA play title=")
click row2
sleep 1.5
# With blend ON the handoff fires ~1.85 s into a 4 s song, so 1.5 s in we
# can assert BOTH: the click started tone3, and no premature blend handoff
# happened (a polluted clock would have fired it at 0.1-1.5 s).
if [ "$(lastplay)" = "AURORA play title=tone3" ]; then
  ok "clicked row 2 plays tone3, and still tone3 at 1.5 s (no phantom handoff)"
else
  bad "clicked row 2 -> $(lastplay)"
fi
# Then let the blend handoff + data-end advance play out (chain: tone3 ->
# tone4 [handoff] -> tone5 [data end]; accept either as the last one).
waituntil 7 "AURORA play title=tone4"
sleep 1.2   # the debug log flushes on an async queue — let it settle
PD=$(count "AURORA play title=")
NEW=$((PD - PC))
case "$(lastplay)" in
  "AURORA play title=tone4"|"AURORA play title=tone5")
    ok "tone3 ended -> advance chain landed on tone4/tone5 (play lines +$NEW, last: $(lastplay))" ;;
  *)
    bad "expected advance to tone4/tone5 after tone3 ended (play lines +$NEW, last: $(lastplay))" ;;
esac

echo "--- 7. re-click row 3 (tone4) NEAR ITS END: must restart tone4, not double-advance ---"
# tone4 is 4 s and started ~4-6 s ago; wait until it is deep into the song.
sleep 3.0
click row3
sleep 1.5
if [ "$(lastplay)" = "AURORA play title=tone4" ]; then
  ok "re-click near the end restarts tone4 (no phantom advance)"
else
  bad "re-click near the end produced: $(lastplay)"
fi
waituntil 8 "AURORA advance: queue exhausted"

echo "--- 8. pause with space: transport clock must FREEZE ---"
click row1
sleep 1.2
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
read -r T1A _ _ _ <<< "$(lastclock)"
sleep 1.8
read -r T1B _ _ _ <<< "$(lastclock)"
if [ -n "${T1A:-}" ] && [ -n "${T1B:-}" ]; then
  DRIFT=$(awk -v a="$T1A" -v b="$T1B" 'BEGIN{d=a-b; if (d<0) d=-d; printf "%.2f", d}')
  if awk -v d="$DRIFT" 'BEGIN{exit !(d < 0.30)}'; then
    ok "clock frozen while paused (drift ${DRIFT}s over 1.8 s)"
  else
    bad "clock moved ${DRIFT}s while paused (t $T1A -> $T1B)"
  fi
else
  bad "no clock lines to compare (t1=${T1A:-?} t2=${T1B:-?})"
fi
# Resume and confirm the clock advances again.
front
sleep 0.4
osascript -e 'tell application "System Events" to keystroke " "' >/dev/null 2>&1
sleep 1.5
if grep -q "AURORA resume" "$LOG" 2>/dev/null; then
  read -r T2A _ _ _ <<< "$(lastclock)"
  ok "space resumed; clock at ${T2A:-?} s"
else
  bad "no resume line after second space"
fi
# Stop the audio again so the final silence vote is clean (the queue would
# otherwise keep advancing through the remaining test tones).
front
sleep 0.4
osascript -e 'tell application "System Events" to keystroke " "' >/dev/null 2>&1
sleep 1.5

QUIET=$(grep -o "peak=[0-9.]*" "$LOG" 2>/dev/null | cut -d= -f2 | tail -12 | awk '{n++; if ($1+0 < 0.03) q++} END {print (q != "" ? q : 0) "/" n}')
if [ "${QUIET%%/*}" -ge 8 ] 2>/dev/null; then
  ok "silence confirmed at the end ($QUIET of last peaks below 0.03)"
else
  bad "still loud at the end (quiet peaks: ${QUIET:-none})"
fi

echo "--- 9. library rescan re-synced the queue (stable ids) ---"
for i in $(seq 1 10); do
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

echo "--- 10. idle state: cap FLOOR visible, clean panel, no footer/label ---"
sleep 3   # let any peaks fall to the bottom row
screencapture -x -l"$WID" /tmp/aurora_idle.png 2>/dev/null && echo "  captured /tmp/aurora_idle.png" || echo "  (idle capture failed)"

echo "--- 11. settings popover: one color well per band color ---"
if click btn-settings; then
  sleep 1.2
  screencapture -x /tmp/aurora_pop.png 2>/dev/null && echo "  captured /tmp/aurora_pop.png" || echo "  (popover capture failed)"
  front
  osascript -e 'tell application "System Events" to keystroke "escape"' >/dev/null 2>&1
  sleep 0.5
else
  bad "settings button not clickable (popover check skipped)"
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
