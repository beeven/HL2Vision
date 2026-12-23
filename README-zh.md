# Half-Life 2 Vision

在 **Apple Vision Pro** 上玩 **Half-Life 2、Half-Life 2: Episode One 和 Half-Life 2: Episode Two**。

这个非官方移植基于 [Klepton](https://github.com/shinyquagsire23/Klepton) 和 [HL2Quest](https://github.com/alferiko/half-life-2-stanalone-quest-releases)。Mac 安装器用你的 Apple 账号在本机构建并签名 visionOS 应用，然后将它安装到头显。游戏直接在 Vision Pro 上运行，游玩时无需连接 Mac 串流。

**[下载 Mac 安装器 · GitHub Releases](https://github.com/beeven/HL2Vision/releases)**　·　[English](README.md)　·　[安装器构建说明](installer/README.md)

![Half-Life 2 Vision 安装确认页，展示三部游戏](docs/installer/install.png)

## 开始之前

- 一台 Apple silicon Mac，安装 Xcode 26 或更新版本及 visionOS SDK。Mac 需至少有 5 GB 可用空间，安装 Xcode 和 SDK 还需额外空间。
- 一个已在 Xcode 登录的 Apple 账号。免费个人团队也可以使用，签名到期后用同一团队重新安装即可续签。
- 一台已在 Xcode 中配对并开启开发者模式的 Apple Vision Pro。请让两台设备连接同一 Wi-Fi。
- 你拥有的游戏文件。安装器不包含 Valve 游戏本体，下载 HL2Quest VR 资源也不能代替游戏文件。

## 安装与游玩

1. 在 [Releases](https://github.com/beeven/HL2Vision/releases) 下载 **HL2VisionInstaller.dmg**，打开磁盘映像，将 **Half-Life 2 Vision Installer** 拖到「应用程序」。首个预发布版已用 Developer ID 签名，尚未通过 Apple 公证，macOS 可能阻止首次打开。
2. 打开安装器，按提示补齐缺少的组件、选择签名团队并配对头显。五项检查通过后，点「Continue」（下一步）。
3. 核对设备和应用标识，点「Build & Install」（构建并安装）。保持头显解锁。若安装后没有自动启动，在头显主屏幕打开 **Half Life 2**。
4. 在头显启动器中登录 Steam，选择已拥有的游戏进行下载，也可以选择已有的游戏目录。使用应用内下载时，启动器会同时获取三部游戏共用的 HL2Quest VR 资源。需要离线导入时，在 **Import APK** 选择 [HL2VR-Standalone-1.03.5.apk](https://github.com/alferiko/half-life-2-stanalone-quest-releases/releases/tag/1.03.5)。
5. 等待资源解包、校验完成，选择 **HL2**、**Ep1** 或 **Ep2**，点 **Launch**。使用 PS VR2 Sense 时，左手 Menu 打开游戏菜单，右手 Menu 打开或关闭 Options。

| 环境检查 | 安装完成 |
| --- | --- |
| ![检查 Mac、Xcode、SDK、账号和头显](docs/installer/setup.png) | ![安装完成后的头显操作指引](docs/installer/done.png) |

截图由安装器的 SwiftUI 界面渲染，账号和设备均为示例数据。
