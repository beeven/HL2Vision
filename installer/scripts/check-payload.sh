#!/bin/bash
# Rebuild from the actual shipped files. No headset, signing team or local
# checkout paths should be needed to compile the visionOS project.
set -euo pipefail
cd "$(dirname "$0")/../.."
app="installer/build/Half-Life 2 Vision Installer.app"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ditto "$app/Contents/Resources/payload" "$work/src"
export KLEPTON_TARGET=hl2 KLEPTON_TEAM=EXAMPLE123 KLEPTON_LOW_LATENCY=0 KLEPTON_ENTITLEMENTS=1 KLEPTON_EVA=0
KLEPTON_LIBS=$(sed -n 's/^    static let hl2GuestLibs = "\(.*\)"$/\1/p' installer/Sources/HL2VisionInstaller/InstallerCore.swift)
test -n "$KLEPTON_LIBS"
export KLEPTON_LIBS
cd "$work/src/visionos"
xcrun python3 gen_xcodeproj.py
xcodebuild -project KleptonHalfLife2VR.xcodeproj -scheme KleptonHalfLife2VR \
  -configuration Release -destination 'generic/platform=visionOS' \
  -derivedDataPath "$work/dd" CODE_SIGNING_ALLOWED=NO -quiet build
test -f "$work/dd/Build/Products/Release-xros/KleptonHalfLife2VR.app/SteamLauncherKit_SteamLauncherKit.bundle/QuestIndex.deflate"
echo "Packaged visionOS project passed the offline build."
