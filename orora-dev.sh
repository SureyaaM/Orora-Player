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
# Debug logging: `open` detaches stderr, so mirror the ORORA_DEBUG log
# lines to a file (the app honors ORORA_DEBUG_FILE):
#
#   ORORA_IMPORT=/tmp/tone.mp3 ORORA_DEBUG=1 \
#   ORORA_DEBUG_FILE=/tmp/orora.log ./orora-dev.sh
#   sleep 15; grep "ORORA" /tmp/orora.log | head
#
# Multiple import files: newline-separated ORORA_IMPORT (first file plays).
cd "$(dirname "$0")"

ARGS=()
for v in ORORA_IMPORT ORORA_DEBUG ORORA_DEBUG_FILE ORORA_MUSIC_ROOT ORORA_WINDOW ORORA_POP_CONTROL; do
  if [ -n "${!v}" ]; then ARGS+=(--env "$v=${!v}"); fi
done

open -n -F "${ARGS[@]}" ./build/"Orora Player.app"   # -F: no state restoration (deterministic test window)
echo "Orora launched via open (debug file: ${ORORA_DEBUG_FILE:-off})"
