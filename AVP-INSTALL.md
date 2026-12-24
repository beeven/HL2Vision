# Installing Half-Life 2 Vision on Apple Vision Pro

Half-Life 2 Vision runs Half-Life 2, Episode One and Episode Two in VR on Apple Vision Pro. It builds on [Klepton](https://github.com/shinyquagsire23/Klepton) and [HL2Quest](https://github.com/alferiko/half-life-2-stanalone-quest-releases). A Mac installer builds the headset app, signs it with your Apple account and installs it. After that, the game runs on the headset without a Mac or PC.

## Requirements

- An Apple silicon Mac with Xcode 26 or later and the visionOS platform installed (Xcode > Settings > Components)
- At least 5 GB of free space on the Mac after installing those
- Apple Vision Pro on visionOS 26 or later, paired with Xcode, with Developer Mode on
- An Apple account signed in to Xcode. A free one works, but the app then needs reinstalling every 7 days
- The Mac and the headset on the same Wi-Fi network
- PlayStation VR2 Sense controllers
- Your own copy of Half-Life 2, and of each episode you want to play (see Game files)

## Game files

You need to supply your own game files, legally obtained from a copy you own. Neither this repository nor the installer contains the retail games.

- **From Steam:** sign in to Steam in the headset app and download the games your account owns.
- **From a folder:** choose an existing game folder in the headset app. The app expects it to be named `srceng` and to hold `hl2` and `platform`, plus `episodic` for Episode One and `ep2` for Episode Two. The episodes also need `hl2`. The app uses this folder as it is, so it must already include the HL2Quest VR resources.
- **VR resources:** games downloaded from Steam also need the shared HL2Quest resources, about 761 MB. The app fetches them when you download a game. You can also download [HL2VR-Standalone-1.03.5.apk](https://github.com/alferiko/half-life-2-stanalone-quest-releases/releases/tag/1.03.5) and choose **Import APK** in the app. They don't replace the game files.

## Build

The installer does the build for you, using the headset app's source and the prebuilt frameworks it carries. Those frameworks aren't in this repository, so a checkout can't build the headset app without them.

1. Download **HL2VisionInstaller.dmg** from [Releases](https://github.com/beeven/HL2Vision/releases), open it and drag **Half-Life 2 Vision Installer** to Applications.
2. Open the installer. The first preview is signed but not notarized by Apple, so macOS may block it. If it does, go to **System Settings > Privacy & Security**, choose **Open Anyway**, then open it again.
3. Follow the prompts to add anything that's missing, then pick your signing team and your headset. When all five checks pass, click **Continue**.

To build the installer yourself, see [installer/README.md](installer/README.md).

## Install on Apple Vision Pro

1. In the installer, check the headset and bundle ID, then click **Build & Install**. Keep the headset unlocked.
2. If the app doesn't open by itself, open **Half Life 2** from Home View.
3. Add your game files as described above and wait for the app to check them.
4. Choose **HL2**, **Ep1** or **Ep2** and press **Launch**.

With a free Apple account, run the installer again with the same team every 7 days to renew the app.

## Controls and known issues

- Use PlayStation VR2 Sense controllers. Hand tracking only covers pointing and the trigger. The left Menu button opens the game menu and the right Menu button toggles **Options**.
- Keep the same bundle ID when you reinstall. A new one installs a separate app, which has to download the game files again.
- This is an early preview.
