#!/bin/bash
# Builds "Half-Life 2 Vision Installer.app" (with its source + runtime-kit
# payload) and a DMG around it.
#
#   bash installer/scripts/package.sh              # ad-hoc signed (local testing)
#   HL2_RELEASE=1 HL2_NOTARY_PROFILE=ac_notary bash installer/scripts/package.sh
#
# Env:
#   HL2_SKIP_BUILD=1    reuse the existing release binary
#   HL2_RELEASE=1       Developer ID sign with hardened runtime (+ notarize if a profile is given)
#   HL2_SIGN_ID=...     override the signing identity
#   HL2_NOTARY_PROFILE= notarytool keychain profile for notarization
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"

APP_NAME="Half-Life 2 Vision Installer"
OUT="$ROOT/installer/build"
APP="$OUT/$APP_NAME.app"

if [ "${HL2_SKIP_BUILD:-0}" != "1" ]; then
  swift build -c release --package-path installer
fi
BIN_DIR="$(swift build -c release --package-path installer --show-bin-path)"
BIN="$BIN_DIR/HL2VisionInstaller"
[ -f "$BIN" ] || { echo "missing built binary: $BIN"; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HL2VisionInstaller"
cp installer/App/Info.plist "$APP/Contents/Info.plist"
if [ -f installer/App/AppIcon.icns ]; then
  cp installer/App/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# --- Payload: the visionOS app's source + the prebuilt runtime/guest/ANGLE frameworks ---
PAYLOAD="$APP/Contents/Resources/payload"
mkdir -p "$PAYLOAD"
# Source only: generated projects, build products, and the *whole* Frameworks dir stay out;
# the frameworks this app actually needs are copied by name below.
rsync -a --exclude build --exclude Frameworks --exclude '*.xcodeproj' --exclude .build \
  --exclude __pycache__ --exclude .DS_Store \
  --exclude xcuserdata --exclude .swiftpm --exclude "*.mobileprovision" --exclude "*.p12" --exclude "*.p8" \
  visionos/ "$PAYLOAD/visionos/"
mkdir -p "$PAYLOAD/visionos/Frameworks" "$PAYLOAD/build"
for f in hl2 ANGLE_libEGL.xcframework ANGLE_libGLESv2.xcframework MoltenVK.xcframework; do
  [ -e "visionos/Frameworks/$f" ] || { echo "missing visionos/Frameworks/$f"; exit 1; }
  rsync -a "visionos/Frameworks/$f" "$PAYLOAD/visionos/Frameworks/"
done
[ -d build/Klepton.xcframework ] || { echo "missing build/Klepton.xcframework (run make xros)"; exit 1; }
rsync -a build/Klepton.xcframework "$PAYLOAD/build/"
# Header search paths in the generated project point at ../runtime.
rsync -a --exclude __pycache__ --exclude .DS_Store runtime/ "$PAYLOAD/runtime/"
printf '%s-%s\n' "$(git rev-parse --short HEAD 2>/dev/null || echo nogit)" "$(date +%Y%m%d-%H%M%S)" > "$PAYLOAD/PAYLOAD_VERSION"

# --- Sign ---
if [ "${HL2_RELEASE:-0}" = "1" ]; then
  SIGN_ID="${HL2_SIGN_ID:-Developer ID Application: Yu Ye (84HY29FJ2B)}"
  echo "signing with: $SIGN_ID"
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP"
  if [ -n "${HL2_NOTARY_PROFILE:-}" ]; then
    ZIP="$OUT/HL2VisionInstaller-notarize.zip"
    ditto -c -k --keepParent "$APP" "$ZIP"
    xcrun notarytool submit "$ZIP" --keychain-profile "$HL2_NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    rm -f "$ZIP"
  fi
elif [ -n "${HL2_SIGN_ID:-}" ]; then
  codesign --force --deep --sign "$HL2_SIGN_ID" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi

# --- DMG ---
DMG_DIR="$OUT/dmg"
DMG="$OUT/HL2VisionInstaller.dmg"
rm -rf "$DMG_DIR"
mkdir -p "$DMG_DIR"
ditto "$APP" "$DMG_DIR/$APP_NAME.app"
ln -s /Applications "$DMG_DIR/Applications"
rm -f "$DMG"
hdiutil create -volname "Half-Life 2 Vision Installer" -srcfolder "$DMG_DIR" -ov -format UDZO "$DMG" >/dev/null

if [ "${HL2_RELEASE:-0}" = "1" ]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
  codesign --verify --strict "$DMG"
fi
codesign --verify --deep --strict "$APP"
hdiutil verify "$DMG" >/dev/null
(cd "$OUT" && shasum -a 256 HL2VisionInstaller.dmg > HL2VisionInstaller.dmg.sha256)
echo "app: $APP"
echo "dmg: $DMG"
du -sh "$APP" "$DMG"
