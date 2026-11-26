#!/bin/bash
# Real-render lobby screenshot via Xvfb + Mesa (same pattern as the
# Stage 1 sprite verification: virtual display, real GL via llvmpipe,
# viewport capture to PNG — headless Godot cannot capture pixels).
# Usage: tools/lobby_shot.sh
# Output: ~/workspace/lobby-verification/lobby_shot.png (+ _cleared.png)
set -e
cd "$(dirname "$0")/.."
mkdir -p ~/workspace/lobby-verification
xvfb-run -a -s "-screen 0 1280x720x24" \
  ~/godot/godot --path . --resolution 1280x720 \
  res://tests/lobby_shot.tscn
ls -la ~/workspace/lobby-verification/
