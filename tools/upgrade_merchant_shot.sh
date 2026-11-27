#!/bin/bash
# Real-render Dark Merchant shop screenshot (with the Upgrade Merchant
# section) via Xvfb + Mesa — same pattern as tools/recipe_shot.sh:
# virtual display, real GL via llvmpipe, viewport capture to PNG.
# Usage: tools/upgrade_merchant_shot.sh
# Output: ~/workspace/battle-verification/upgrade_merchant_shop.png
set -e
cd "$(dirname "$0")/.."
mkdir -p ~/workspace/battle-verification
xvfb-run -a -s "-screen 0 1280x720x24" \
  ~/godot/godot --path . --resolution 1280x720 \
  res://tests/upgrade_merchant_shot.tscn
ls -la ~/workspace/battle-verification/upgrade_merchant_shop.png
