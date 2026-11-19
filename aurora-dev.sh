#!/bin/bash
# Dev launcher — starts the built app the way a real user launch does:
# `open` (LaunchServices), NOT a direct exec of the bundle binary.
#
# Why not direct-exec: a directly executed bundle binary spins its main
# thread in an Apple-event window-restoration loop (`_handleAEOpenEvent →
# _reopenWindowsAsNecessaryIncludingRestorableState`, confirmed by sample),
# which starves main-run-loop timers. The volume ramp then never fires and
# the smoke run is silent — even though the identical engine topology
# produces audio in a standalone process. Via `open` everything works.
#
# Debug logging: `open` detaches stderr, so mirror the AURORA_DEBUG log
# lines to a file (the app honors AURORA_DEBUG_FILE):
#
#   AURORA_IMPORT=/tmp/tone.mp3 AURORA_DEBUG=1 \
#   AURORA_DEBUG_FILE=/tmp/aurora.log ./aurora-dev.sh
#   sleep 15; grep "AURORA" /tmp/aurora.log | head
#
# Multiple import files: newline-separated AURORA_IMPORT (first file plays).
cd "$(dirname "$0")"

ARGS=()
for v in AURORA_IMPORT AURORA_DEBUG AURORA_DEBUG_FILE AURORA_MUSIC_ROOT AURORA_WINDOW AURORA_POP_CONTROL; do
  if [ -n "${!v}" ]; then ARGS+=(--env "$v=${!v}"); fi
done

open -n -F "${ARGS[@]}" ./build/Aurora.app   # -F: no state restoration (deterministic test window)
echo "Aurora launched via open (debug file: ${AURORA_DEBUG_FILE:-off})"
