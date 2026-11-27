#!/bin/bash
# Real-render gallery screenshots via Xvfb + Mesa (same pattern as
# tools/lobby_shot.sh: virtual display, real GL via llvmpipe,
# viewport capture to PNG — headless Godot cannot capture pixels).
# Usage: tools/gallery_shot.sh
# Output: ~/workspace/gallery-verification/gallery_shot.png
#         ~/workspace/gallery-verification/gallery_shot_all.png
set -e
cd "$(dirname "$0")/.."
mkdir -p ~/workspace/gallery-verification
xvfb-run -a -s "-screen 0 1280x720x24" \
  ~/godot/godot --path . --resolution 1280x720 \
  res://tests/gallery_shot.tscn
ls -la ~/workspace/gallery-verification/
