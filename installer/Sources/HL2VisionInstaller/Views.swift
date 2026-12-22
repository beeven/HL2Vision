import SwiftUI
import AppKit

struct RootView: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        HStack(spacing: 0) {
            ChapterRail(screen: model.screen)
            Group {
                switch model.screen {
                case .setup: SetupView()
                case .install: InstallView()
                case .done: DoneView()
                }
            }.frame(width: 650, height: 638)
        }
        .background(Color(red: 0.116, green: 0.125, blue: 0.14))
        .tint(VisionStyle.orange)
        .preferredColorScheme(.dark)
        .task { await model.begin() }
        .sheet(isPresented: $model.showPairingGuide) { PairingGuideSheet() }
        .sheet(isPresented: $model.showDevModeGuide) { DeveloperModeSheet() }
    }
}

// MARK: - Shared pieces

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.046))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07))
            )
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

struct StateIcon: View {
    let state: CheckState
    var body: some View {
        Group {
            switch state {
            case .ok:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.42, green: 0.84, blue: 0.63))
            case .missing:
                Image(systemName: "exclamationmark.circle").foregroundStyle(VisionStyle.orange)
            case .warning:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .working:
                ProgressView().controlSize(.small)
            }
        }
        .font(.system(size: 17))
        .frame(width: 22, height: 22)
    }
}

struct CheckRow: View {
    let state: CheckState
    let title: String
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StateIcon(state: state)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 12)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
            }
        }
        .card()
    }
}

struct SummaryRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 86, alignment: .leading)
            Text(value).font(.system(size: 13, weight: .medium)).textSelection(.enabled)
            Spacer()
        }
    }
}

// MARK: - Setup

struct SetupView: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HeaderView()

            ScrollView {
                VStack(spacing: 8) {
                    CheckRow(
                        state: model.diskOK ? .ok : .missing,
                        title: "这台 Mac",
                        detail: "Apple silicon  ·  macOS \(macVersion)  ·  可用空间 \(Int(model.diskFreeGB)) GB" + (model.diskOK ? "" : "（至少需要 5 GB）")
                    )
                    CheckRow(
                        state: model.xcodeState,
                        title: "Xcode",
                        detail: model.xcodeDetail,
                        actionTitle: model.xcodeActionTitle,
                        action: { model.performXcodeAction() }
                    )
                    CheckRow(
                        state: model.sdkVersion != nil ? .ok : (model.isDownloadingPlatform ? .working : .missing),
                        title: "visionOS 支持",
                        detail: model.sdkDetail,
                        actionTitle: (model.sdkVersion == nil && !model.isDownloadingPlatform) ? "安装 visionOS 支持" : nil,
                        action: { model.downloadVisionOSSupport() }
                    )
                    AccountRow()
                    HeadsetRow()

                    if model.isDownloadingPlatform || model.platformError != nil {
                        PlatformBox()
                    }
                }
            }

            footer
        }
        .padding(24)
    }

    private var macVersion: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button { Task { await model.refreshAll() } } label: {
                Label("重新检查", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isRefreshing || model.isInstalling || model.isDownloadingPlatform)
            if model.isRefreshing { ProgressView().controlSize(.small) }
            Spacer()
            Button("下一步") { model.screen = .install }
                .buttonStyle(InstallAction())
                .disabled(!model.canContinue)
                .keyboardShortcut(.defaultAction)
        }
    }
}

struct AccountRow: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StateIcon(state: model.accountState)
            VStack(alignment: .leading, spacing: 6) {
                Text("Apple 账号").font(.system(size: 14, weight: .semibold))
                Text(model.accountDetail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.teams.isEmpty {
                    HStack(spacing: 8) {
                        Text("签名团队").font(.system(size: 12)).foregroundStyle(.secondary)
                        Picker("签名团队", selection: $model.selectedTeamID) {
                            ForEach(model.teams) { team in
                                Text(team.label).tag(Optional(team.id))
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 380)
                    }
                    if let t = model.selectedTeam, t.isFree {
                        Text("免费签名有效期为 7 天，到期后重新安装即可续签。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 12)
            if model.teams.isEmpty {
                Button("打开 Xcode") { model.openXcode() }
            }
        }
        .card()
    }
}

struct HeadsetRow: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StateIcon(state: model.headsetState)
            VStack(alignment: .leading, spacing: 3) {
                Text("Vision Pro").font(.system(size: 14, weight: .semibold))
                Text(model.headsetDetail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if model.headsets.count > 1 {
                Picker("选择头显", selection: $model.selectedHeadsetUDID) {
                    ForEach(model.headsets) { headset in
                        Text(headset.name).tag(Optional(headset.udid))
                    }
                }.labelsHidden().frame(maxWidth: 175)
            }
            if let title = model.headsetActionTitle {
                Button(title) { model.performHeadsetAction() }
            }
        }
        .card()
    }
}

struct PlatformBox: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.isDownloadingPlatform {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在下载并安装 visionOS 支持（可能几个 GB，请保持联网）…")
                        .font(.system(size: 12))
                }
            }
            ForEach(Array(model.platformLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let err = model.platformError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .card()
    }
}

// MARK: - Install

struct InstallView: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HeaderView()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        SummaryRow(label: "签名团队", value: teamText)
                        SummaryRow(label: "应用标识", value: model.bundleID ?? "—")
                        Divider()
                        SummaryRow(label: "安装设备", value: deviceText)
                        SummaryRow(label: "应用名称", value: "Half Life 2（visionOS）")
                    }
                    .card()

                    if model.isInstalling {
                        progressCard
                    } else if let err = model.installError {
                        errorCard(err)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("安装后，在头显中选择游戏").font(.headline)
                            HStack(spacing: 14) {
                                ForEach(VisionStyle.covers.indices, id: \.self) { i in
                                    ZStack(alignment: .bottomLeading) {
                                        Image(nsImage: VisionStyle.covers[i])
                                            .resizable().scaledToFill().frame(width: 174, height: 110).clipped()
                                        LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                                        Text(["Half-Life 2", "Episode One", "Episode Two"][i])
                                            .font(.headline).padding(10)
                                    }.frame(width: 174, height: 110).clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                            Text("安装器不含游戏本体。请在头显中登录 Steam 下载已拥有的游戏，或使用已有文件。")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.padding(14)
                    }
                }
            }

            HStack {
                Button("返回检查") { model.screen = .setup }
                    .disabled(model.isInstalling)
                Spacer()
                if !model.isInstalling {
                    Button(model.installError == nil ? "开始构建并安装" : "重试") { model.startInstall() }
                        .buttonStyle(InstallAction())
                        .keyboardShortcut(.defaultAction)
                }
            }

            Text("首次构建可能需要几分钟。请保持头显解锁，并与 Mac 连接同一网络。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }

    private var teamText: String {
        guard let t = model.selectedTeam else { return "—" }
        return "\(t.name) (\(t.id))" + (t.isFree ? " · 免费个人团队" : "")
    }

    private var deviceText: String {
        guard let h = model.selectedHeadset else { return "—" }
        return "\(h.name) · visionOS \(h.osVersion)"
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(model.phase.rawValue).font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.logTail.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
            }
            .frame(height: 170)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07))
            )
            .defaultScrollAnchor(.bottom)

            HStack {
                Text(model.currentLine)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("打开完整日志") { model.openLog() }
                    .controlSize(.small)
            }
        }
        .card()
    }

    private func errorCard(_ err: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("安装未完成", systemImage: "xmark.octagon.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.red)
            Text(err)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack {
                Spacer()
                Button("打开完整日志") { model.openLog() }.controlSize(.small)
            }
        }
        .card()
    }
}

// MARK: - Done

struct DoneView: View {
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(Color(red: 0.42, green: 0.84, blue: 0.63))
            Text("安装完成").font(.system(size: 28, weight: .bold))
            if let r = model.result {
                Text("\(model.selectedHeadset?.name ?? "Vision Pro") · \(r.bundleID)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 9) {
                DoneBullet(text: "戴上 Vision Pro，在主屏幕打开 “Half Life 2”。")
                DoneBullet(text: "在启动器中下载 HL2Quest VR 资源（约 761 MB），也可以导入对应的 APK。")
                DoneBullet(text: "登录 Steam 下载已拥有的游戏，或选择已有的游戏文件夹。")
                if model.selectedTeam?.isFree == true {
                    DoneBullet(text: "免费签名 7 天后到期。使用同一签名团队重新安装即可续签。")
                }
            }
            .card()
            .frame(maxWidth: 600)

            Spacer()
            HStack(spacing: 12) {
                Button("退出") { NSApplication.shared.terminate(nil) }
                    .controlSize(.large)
                Button("再装一次（续签）") { model.startInstall() }
                    .buttonStyle(InstallAction())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
    }
}

struct DoneBullet: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(VisionStyle.orange)
                .padding(.top, 2)
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Guide sheets

struct GuideSheet: View {
    let title: String
    let steps: [String]
    var footnote: String? = nil
    var showOpenXcode = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: InstallerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 20, weight: .bold))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(i + 1)")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.accentColor.opacity(0.15)))
                        Text(step)
                            .font(.system(size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let footnote {
                Text(footnote).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if showOpenXcode {
                    Button("打开 Xcode") { model.openXcode() }
                }
                Button("知道了") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

struct PairingGuideSheet: View {
    var body: some View {
        GuideSheet(
            title: "配对 Vision Pro",
            steps: [
                "确认 Vision Pro 和这台 Mac 连的是同一个 Wi‑Fi。",
                "在 Mac 上打开 Xcode，菜单 Window › Devices and Simulators（Xcode 27 叫 Device Hub）。",
                "点左上角的 +，选 Pair Nearby Device，再选 Apple Vision Pro。",
                "在 Vision Pro 上打开 设置 › 通用 › 远程设备，选中这台 Mac；然后在 Mac 上点 Next。",
                "Vision Pro 会显示 6 位配对码，把它输入 Mac。",
                "配对完成后回到这个窗口，它会自动识别到 Vision Pro。",
            ],
            footnote: "如果 Vision Pro 还没打开开发者模式，配对完成后在 设置 › 隐私与安全性 › 开发者模式 里打开并重启。",
            showOpenXcode: true
        )
    }
}

struct DeveloperModeSheet: View {
    var body: some View {
        GuideSheet(
            title: "打开开发者模式",
            steps: [
                "戴上 Vision Pro，打开 设置 › 隐私与安全性 › 开发者模式。",
                "打开“开发者模式”开关，按提示重启 Vision Pro。",
                "重启后解锁并戴上 Vision Pro，在弹出提示里选择“打开”。",
                "回到这个窗口，它会自动识别并继续。",
            ],
            footnote: "开发者模式开关需要先完成和这台 Mac 的配对才会出现。"
        )
    }
}
