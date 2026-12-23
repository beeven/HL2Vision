# Half-Life 2 Vision Installer

[Download the Mac installer](https://github.com/beeven/HL2Vision/releases) · [Chinese guide](../README-zh.md)

Built on Klepton and HL2Quest, this installer builds and signs a visionOS app
on your Mac for Half-Life 2, Episode One and Episode Two. On the headset,
download games you own via Steam or supply your existing game files.

![Setup with example account and device data](../docs/installer/setup.png)

The Mac app carries:

- the visionOS app **source** (`visionos/`),
- the already-translated runtime frameworks (`build/Klepton.xcframework`,
  `visionos/Frameworks/{hl2,ANGLE_libEGL,ANGLE_libGLESv2,MoltenVK}`),
- the C runtime headers (`runtime/`),

and on first run copies them to `~/Library/Application Support/HL2VisionInstaller/src`.

## Using the GUI

1. Open **Half-Life 2 Vision Installer**.
2. The setup screen checks, on this Mac: Xcode 26+ (and its license / first
   launch), the visionOS SDK, a signed-in Apple account, at least one signing
   team, and a paired Vision Pro with Developer Mode on and a reachable DDI.
   Anything missing gets a one-click fix (open Xcode, download the visionOS
   platform, pair the headset, …).
3. Choose the signing team and the headset, then **Continue**, then **Build & Install**.
4. The installer generates the Xcode project (`gen_xcodeproj.py`), runs
   `xcodebuild` for the headset, installs the app with `devicectl`, and tries to
   launch it (a 25 s timeout; if the headset is not being worn, the app is
   still installed and can be opened from the Home View).
5. Done screen: device, bundle ID and instructions for installing game data.

Free (personal) signing teams work too: `KLEPTON_EVA=0` is set automatically
(the extended-virtual-addressing entitlement is not available to them). Free
profiles expire after 7 days — reopen the installer and run it again to re-sign.

## Command line (same binary)

```sh
APP="installer/build/Half-Life 2 Vision Installer.app/Contents/MacOS/HL2VisionInstaller"
"$APP" --check     # print Xcode/SDK/team/headset/payload status and exit
"$APP" --install   # do the whole install non-interactively; exits 0 on success
```

Environment overrides:

| Variable | Meaning |
| --- | --- |
| `HL2_INSTALLER_TEAM` | Apple team id to use (default: first non-free team, else first) |
| `HL2_INSTALLER_BUNDLE_ID` | Bundle id for the installed app (default: `hl2vp-t<teamid>.dev.klepton.target.hl2`) |

The bundle id is baked into the app's container; changing it on a headset that
already has game data means the new container has to download the game assets
again (the app downloads them itself on first launch).

## Building the installer

```sh
swift build -c release --package-path installer
bash installer/scripts/package.sh          # ad-hoc signed, for local testing
```

Requires the repo to already contain `build/Klepton.xcframework` (run `make xros`)
and `visionos/Frameworks/{hl2,ANGLE_*,MoltenVK}`. The payload's version string is
`<git short sha>-<timestamp>`, shown in `--check`.

`package.sh` env:

- `HL2_SKIP_BUILD=1` — reuse the existing release binary
- `HL2_RELEASE=1` — sign with Developer ID (`Developer ID Application: Yu Ye (84HY29FJ2B)`)
  with hardened runtime and timestamp; add `HL2_NOTARY_PROFILE=<notarytool keychain profile>`
  to also notarize and staple the app
- `HL2_SIGN_ID=...` — override the signing identity

The result is `installer/build/Half-Life 2 Vision Installer.app` and
`installer/build/HL2VisionInstaller.dmg`.

## How it builds the visionOS app

For the chosen team it runs `visionos/gen_xcodeproj.py` with:

- `KLEPTON_TARGET=hl2`, `KLEPTON_TEAM=<team>`
- `KLEPTON_BUNDLE_ID=<bundle id>` or `KLEPTON_BUNDLE_SCOPE=hl2vp-t<teamid>`
- `KLEPTON_LOW_LATENCY=0`, `KLEPTON_ENTITLEMENTS=1`
- `KLEPTON_EVA=0` for free teams, `1` for paid teams
- `KLEPTON_LIBS=<the 39 hl2 guest library names>` (the payload has the
  translated xcframeworks, not the 177 MB guest `.so` tree, so `gen_xcodeproj`
  is told the list instead of asking `make guestlibs-list`)

then

```sh
xcodebuild -project KleptonHalfLife2VR.xcodeproj -scheme KleptonHalfLife2VR \
  -configuration Release -destination 'platform=visionOS,id=<headset udid>' \
  -derivedDataPath <src>/visionos/build/dd-installer \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=<team> build
xcrun devicectl device install app --device <headset id> <app>
xcrun devicectl device process launch --device <headset id> --terminate-existing <bundle id>
```

Logs: `~/Library/Application Support/HL2VisionInstaller/install.log`.

## Publishing a preview

GitHub Actions compiles the macOS installer on changes to this directory.
The translated frameworks and Developer ID signing key stay on the release Mac.
With the frameworks above, Xcode plus the visionOS SDK, Developer ID and
authenticated GitHub CLI and Git access, bump the version in `App/Info.plist`,
commit on main and run from the repository root:

```sh
bash installer/scripts/release.sh
```

The script signs the app and DMG, verifies them, rebuilds the visionOS project
from a temporary copy of the bundled payload without a device or provisioning,
and checks the SHA-256 file. It then pushes main to the `fork` remote
(`beeven/HL2Vision`) and publishes a GitHub prerelease tagged
`installer-v<version>` with the DMG and checksum. Set `HL2_NOTARY_PROFILE`
to notarize the app before packaging. Otherwise the preview explicitly
discloses that it is signed but not notarized.
