#!/bin/bash
# Dev launcher: inject AURORA_IMPORT, then exec the app binary from inside the
# bundle so the WindowServer/LaunchServices still treat it as the .app (GUI + audio).
export AURORA_IMPORT="${AURORA_IMPORT:-}"
cd "$(dirname "$0")"
exec ./build/Aurora.app/Contents/MacOS/Aurora
