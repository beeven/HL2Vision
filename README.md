# Half-Life 2 Vision

在 **Apple Vision Pro** 上玩 **Half-Life 2、Half-Life 2: Episode One 和 Half-Life 2: Episode Two**。

这个非官方移植基于 [Klepton](https://github.com/shinyquagsire23/Klepton) 和 [HL2Quest](https://github.com/alferiko/half-life-2-stanalone-quest-releases)。Mac 安装器用你的 Apple 账号在本机构建并签名 visionOS 应用，然后将它安装到头显。游戏直接在 Vision Pro 上运行，游玩时无需连接 Mac 串流。

**[下载 Mac 安装器 · GitHub Releases](https://github.com/beeven/Klepton/releases)**　·　[English](#english)　·　[安装器构建说明](installer/README.md)　·　[Klepton 技术说明](#klepton)

![Half-Life 2 Vision 安装确认页，展示三部游戏](docs/installer/install.png)

## 开始之前

- 一台 Apple silicon Mac，安装 Xcode 26 或更新版本及 visionOS SDK。Mac 需至少有 5 GB 可用空间，安装 Xcode 和 SDK 还需额外空间。
- 一个已在 Xcode 登录的 Apple 账号。免费个人团队也可以使用，签名到期后用同一团队重新安装即可续签。
- 一台已在 Xcode 中配对并开启开发者模式的 Apple Vision Pro。请让两台设备连接同一 Wi-Fi。
- 你拥有的游戏文件。安装器不包含 Valve 游戏本体，下载 HL2Quest VR 资源也不能代替游戏文件。

## 安装与游玩

1. 在 [Releases](https://github.com/beeven/Klepton/releases) 下载 **HL2VisionInstaller.dmg**，打开磁盘映像，将 **Half-Life 2 Vision Installer** 拖到「应用程序」。首个预发布版已用 Developer ID 签名，尚未通过 Apple 公证，macOS 可能阻止首次打开。
2. 打开安装器，按提示补齐缺少的组件、选择签名团队并配对头显。五项检查通过后，点「下一步」。
3. 核对设备和应用标识，点「开始构建并安装」。保持头显解锁。若安装后没有自动启动，在头显主屏幕打开 **Half Life 2**。
4. 在头显启动器中登录 Steam，选择已拥有的游戏进行下载，也可以选择已有的游戏目录。使用应用内下载时，启动器会同时获取三部游戏共用的 HL2Quest VR 资源。需要离线导入时，在 **Import APK** 选择 [HL2VR-Standalone-1.03.5.apk](https://github.com/alferiko/half-life-2-stanalone-quest-releases/releases/tag/1.03.5)。
5. 等待资源解包、校验完成，选择 **HL2**、**Ep1** 或 **Ep2**，点 **Launch**。使用 PS VR2 Sense 时，左手 Menu 打开游戏菜单，右手 Menu 打开或关闭 Options。

| 环境检查 | 安装完成 |
| --- | --- |
| ![检查 Mac、Xcode、SDK、账号和头显](docs/installer/setup.png) | ![安装完成后的头显操作指引](docs/installer/done.png) |

截图由安装器的 SwiftUI 界面渲染，账号和设备均为示例数据。

## English

Play **Half-Life 2**, **Episode One** and **Episode Two** directly on Apple Vision Pro. This unofficial port combines [Klepton](https://github.com/shinyquagsire23/Klepton) with [HL2Quest](https://github.com/alferiko/half-life-2-stanalone-quest-releases). The Mac installer builds, signs and installs the visionOS app locally. Once installed, the headset runs the game without a streaming PC.

1. [Download the DMG](https://github.com/beeven/Klepton/releases) on an Apple silicon Mac with Xcode 26+ and the visionOS SDK. The first preview is Developer ID signed and has not been notarized by Apple. macOS may block its first launch.
2. Sign in to Xcode, pair your Vision Pro and enable Developer Mode. Open the installer, select your signing team, then click **下一步** and **开始构建并安装**.
3. Open **Half Life 2** on the headset. Download games you own through Steam or select an existing game folder. The shared VR assets can also be imported from the pinned HL2Quest 1.03.5 APK. The installer does not include the retail game data.
4. Choose a campaign and press **Launch**. On PS VR2 Sense controllers, the left Menu button opens the game menu and the right toggles Options.

This fan project is independent of Valve, Apple and the upstream projects. Thanks to the Klepton, HL2Quest and [Glovebox](https://github.com/glovebox-vr/glovebox) contributors.

---

# Klepton

Running Android ARM64 VR APKs on Apple Vision Pro, no JIT required!

## Architecture

`klepton-ld` translates Android `.so` libraries into loadable Apple `.dylib` and `.framework` libraries, which then link into the Klepton runtime. Klepton currently focuses on Java-thin applications only (no ART, no JVM).

For graphics, GLES 3.2 is translated to a vendored ANGLE GLES 3.0 (with its Metal backend), and Vulkan is translated to MoltenVK.

```
┌─────────────────────────────────────────────────────────────────┐
│  GUEST (translated Mach-O, instruction bytes mostly unmodified) │
│  libil2cpp · libunity · libunityopus · libmain · burst · ...    │
└─────────────────────────────────────────────────────────────────┘
    ↕ imports resolved to Klepton runtime in `klepton-ld`
┌─────────────────────────────────────────────────────────────────┐
│  libklepton_bionic   libc/libm/libdl/pthread/liblog → libSystem │
│  libklepton_ndk      ALooper · ANativeWindow · ASensor · AAsset │ 
│  libklepton_jni      synthetic JavaVM / JNIEnv                  │
│  libklepton_ovrp     ovrp_* reimplementation                    │
│  ...                                                            │
└─────────────────────────────────────────────────────────────────┘
    ↕ Frontend platform (`mains`) and OS-specifics
┌─────────────────────────────────────────────────────────────────┐
│  MoltenVK (Vulkan → Metal)     ANGLE (GLES 3.0)                 │
│  Compositor Services · ARKit · GameController · AVAudioEngine   │
└─────────────────────────────────────────────────────────────────┘
```

While both Android and macOS reserve x18, some (a lot of) older Android applications still use x18, and macOS zeros x18 on context switches. All usage of x18 is patched by `klepton-ld` so that per-library TLS slots are used instead.

Klepton also has the ability to load and patch `.so` files at runtime with `mmap`, but this is only really useful on macOS where JIT is actually allowed. It's likely that some applications will require JIT if they happen to utilize scripting runtimes that expect it (LuaJIT, V8, whatever else).

## Building

See [`BUILDING.md`](BUILDING.md) for the full guide. The short version:

```bash
brew install pkg-config sdl3 apktool          # host dependencies
apktool d -f -o beatsaber beatsaber.apk       # you supply the APK; see BUILDING.md
make check                                    # full regression sweep
```

Quick run scripts:

```bash
./build_run_viewer.sh [target] # build and run macOS frontend
./build_run_vpro.sh [target]  # build and run Vision Pro frontend
./build_run_host.sh [target]  # build and run a guest headless, with a summary
./build_run_host.sh steamlink-vr --shell --view  # Steam VR Link frontend (WIP)
```

Where `[target]` is the name of the target, defaulting to `beatsaber`.

## Status

Currently working well on both macOS and visionOS with minor-to-no graphical issues:

- Beat Saber versions 1.6, 1.28, and 1.40
- BONELAB
- SUPERHOT VR
- Resident Evil 4 VR
- OpenBrush (OpenXR)
- OpenJK XR (Team Beef)
- Counter Strike
- Half Life
- Half Life 2
- Portal
- Vice City
- Into the Radius
- Red Matter 2
- Vampire: The Masquerade - Justice

WIP or not in a great state:

- Steam VR Link (no AWDL mitigations due to entitlement restrictions, XR_EXT_hand_tracking not implemented yet)
- Xbox Cloud Gaming — a separate build that is essentially a web app (a PWA wrapper around the streaming client), not a translated APK
- ZIX

Abandoned due to anticheat, JIT mmaping, or other problems:

- VRChat (Steam Frame APK)