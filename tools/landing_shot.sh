#!/bin/bash
# Real-render landing screenshots via Xvfb + Mesa (same pattern as
# tools/lobby_shot.sh: virtual display, real GL via llvmpipe,
# viewport capture to PNG — headless Godot cannot capture pixels).
# Usage: tools/landing_shot.sh
# Output: ~/workspace/landing-verification/landing_*.png
set -e
cd "$(dirname "$0")/.."
mkdir -p ~/workspace/landing-verification
xvfb-run -a -s "-screen 0 1280x720x24" \
  ~/godot/godot --path . --resolution 1280x720 \
  res://tests/landing_shot.tscn
ls -la ~/workspace/landing-verification/
