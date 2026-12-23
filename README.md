# Half-Life 2 Vision

[简体中文](README-zh.md) · [Download the Mac installer](https://github.com/beeven/HL2Vision/releases) · [Build instructions](installer/README.md)

Play **Half-Life 2**, **Episode One** and **Episode Two** directly on Apple Vision Pro. This unofficial port uses [Klepton](https://github.com/shinyquagsire23/Klepton) and [HL2Quest](https://github.com/alferiko/half-life-2-stanalone-quest-releases). Your Mac builds, signs and installs the visionOS app. Once installed, the game runs on the headset without a streaming PC.

![The installer shows the destination headset and all three campaigns](docs/installer/install.png)

## What you need

- An Apple silicon Mac with Xcode 26 or later, the visionOS SDK and at least 5 GB of free space after installing the tools.
- An Apple Account signed in to Xcode. Free personal teams are supported. Reinstall with the same signing team every seven days to renew a free signature.
- An Apple Vision Pro paired with Xcode, with Developer Mode enabled. Connect both devices to the same Wi-Fi network during installation.
- Your own game files. The shared VR resources do not include the retail games.

## Install on Vision Pro

1. Download **HL2VisionInstaller.dmg** from [Releases](https://github.com/beeven/HL2Vision/releases). Open it and drag **Half-Life 2 Vision Installer** to Applications. The first preview is Developer ID signed but has not been notarized by Apple. macOS may block it on first launch.
2. Open the installer and follow the prompts to set up any missing components. Select your signing team and headset. When all five checks pass, click **Continue**.
3. Confirm the device and bundle ID, then click **Build & Install**. Keep the headset unlocked. If the app does not launch automatically, open **Half Life 2** from Home View.

| System check | Installation complete |
| --- | --- |
| ![Five setup checks and team selector](docs/installer/setup.png) | ![Next steps on the headset](docs/installer/done.png) |

The screenshots show the SwiftUI installer with sample account and device details.

## Choose a campaign

On Vision Pro, sign in to Steam and download a game you own, or select an existing game folder. When you download a game through the launcher, it also fetches the shared HL2Quest VR resources (about 761 MB). To import those resources manually, choose **Import APK** and select [HL2VR-Standalone-1.03.5.apk](https://github.com/alferiko/half-life-2-stanalone-quest-releases/releases/tag/1.03.5).

After verification, select **HL2**, **Ep1** or **Ep2** and press **Launch**. On PS VR2 Sense controllers, the left Menu button opens the game menu and the right Menu button toggles **Options**.

Thanks to the [Glovebox](https://github.com/glovebox-vr/glovebox) contributors for their Steam download work. This fan project is independent of Valve, Apple and the upstream projects.
