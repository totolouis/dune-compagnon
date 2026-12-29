#!/bin/bash
# Rebuild the sprite sheet and app icon from Resources/palette.json.
#   Scripts/sprites.sh            everything
#   Scripts/sprites.sh walk run   only preview those animations (.build/preview.png)
#   Scripts/sprites.sh --photos   measure the palette again from Photos/1.jpg ... 6.jpg first
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product SpriteForge
forge="$(swift build -c release --show-bin-path)/SpriteForge"
if [ "${1:-}" = "--photos" ]; then "$forge" palette; shift; fi
"$forge" sprites "$@"
if [ $# -eq 0 ]; then
  "$forge" icon
  iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns
fi
