#!/bin/bash
# Builds installer/App/AppIcon.icns from the visionOS app's layered artwork.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(cd .. && pwd)"
BACK="$ROOT/visionos/Assets.xcassets/AppIcon-hl2.solidimagestack/Back.solidimagestacklayer/Content.imageset/visionos-background.png"
FRONT="$ROOT/visionos/Assets.xcassets/AppIcon-hl2.solidimagestack/Front.solidimagestacklayer/Content.imageset/visionos-foreground.png"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swift scripts/make-icon.swift "$BACK" "$FRONT" "$TMP/icon_1024.png"
mkdir -p "$TMP/AppIcon.iconset"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$TMP/icon_1024.png" --out "$TMP/AppIcon.iconset/icon_${sz}x${sz}.png" >/dev/null
  sips -z "$((sz * 2))" "$((sz * 2))" "$TMP/icon_1024.png" --out "$TMP/AppIcon.iconset/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/AppIcon.iconset" -o App/AppIcon.icns
echo "made installer/App/AppIcon.icns"
