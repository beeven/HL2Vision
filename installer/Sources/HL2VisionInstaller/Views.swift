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
                        title: "This Mac",
                        detail: "Apple silicon  ·  macOS \(macVersion)  ·  \(Int(model.diskFreeGB)) GB available" + (model.diskOK ? "" : " (5 GB required)")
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
                        title: "visionOS support",
                        detail: model.sdkDetail,
                        actionTitle: (model.sdkVersion == nil && !model.isDownloadingPlatform) ? "Install SDK" : nil,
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
                Label("Check again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isRefreshing || model.isInstalling || model.isDownloadingPlatform)
            if model.isRefreshing { ProgressView().controlSize(.small) }
            Spacer()
            Button("Continue") { model.screen = .install }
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
                Text("Apple Account").font(.system(size: 14, weight: .semibold))
                Text(model.accountDetail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.teams.isEmpty {
                    HStack(spacing: 8) {
                        Text("Signing team").font(.system(size: 12)).foregroundStyle(.secondary)
                        Picker("Signing team", selection: $model.selectedTeamID) {
                            ForEach(model.teams) { team in
                                Text(team.label).tag(Optional(team.id))
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 380)
                    }
                    if let t = model.selectedTeam, t.isFree {
                        Text("Free signing lasts 7 days. Reinstall to renew.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 12)
            if model.teams.isEmpty {
                Button("Open Xcode") { model.openXcode() }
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
                Picker("Choose a headset", selection: $model.selectedHeadsetUDID) {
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
                    Text("Installing visionOS support. Stay online for this multi-GB download…")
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
                        SummaryRow(label: "Signing team", value: teamText)
                        SummaryRow(label: "Bundle ID", value: model.bundleID ?? "—")
                        Divider()
                        SummaryRow(label: "Device", value: deviceText)
                        SummaryRow(label: "App", value: "Half Life 2 (visionOS)")
                    }
                    .card()

                    if model.isInstalling {
                        progressCard
                    } else if let err = model.installError {
                        errorCard(err)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Choose a game on Vision Pro after installation").font(.headline)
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
                            Text("Game files are not included. Sign in to Steam on Vision Pro to download games you own, or use your existing files.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.padding(14)
                    }
                }
            }

            HStack {
                Button("Back") { model.screen = .setup }
                    .disabled(model.isInstalling)
                Spacer()
                if !model.isInstalling {
                    Button(model.installError == nil ? "Build & Install" : "Retry") { model.startInstall() }
                        .buttonStyle(InstallAction())
                        .keyboardShortcut(.defaultAction)
                }
            }

            Text("The first build may take a few minutes. Keep Vision Pro unlocked and on the same Wi-Fi as your Mac.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }

    private var teamText: String {
        guard let t = model.selectedTeam else { return "—" }
        return "\(t.name) (\(t.id))" + (t.isFree ? " · Personal Team" : "")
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
                Button("Open full log") { model.openLog() }
                    .controlSize(.small)
            }
        }
        .card()
    }

    private func errorCard(_ err: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Installation failed", systemImage: "xmark.octagon.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.red)
            Text(err)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack {
                Spacer()
                Button("Open full log") { model.openLog() }.controlSize(.small)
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
            Text("Installation complete").font(.system(size: 28, weight: .bold))
            if let r = model.result {
                Text("\(model.selectedHeadset?.name ?? "Vision Pro") · \(r.bundleID)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 9) {
                DoneBullet(text: "Open “Half Life 2” from Home View on Vision Pro.")
                DoneBullet(text: "Download the shared HL2Quest VR resources (761 MB) in the launcher or import the matching APK.")
                DoneBullet(text: "Sign in to Steam to download games you own, or select an existing game folder.")
                if model.selectedTeam?.isFree == true {
                    DoneBullet(text: "Free signing expires in 7 days. Reinstall with the same team to renew.")
                }
            }
            .card()
            .frame(maxWidth: 600)

            Spacer()
            HStack(spacing: 12) {
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .controlSize(.large)
                Button("Reinstall & Re-sign") { model.startInstall() }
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
                    Button("Open Xcode") { model.openXcode() }
                }
                Button("Got it") { dismiss() }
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
            title: "Pair Vision Pro",
            steps: [
                "Connect Vision Pro and this Mac to the same Wi-Fi network.",
                "In Xcode, open Window › Devices and Simulators (Device Hub in Xcode 27).",
                "Click +, then choose Pair Nearby Device › Apple Vision Pro.",
                "On Vision Pro, open Settings › General › Remote Devices and select this Mac. Click Next on your Mac.",
                "Enter the six-digit code shown on Vision Pro on your Mac.",
                "Return to the installer. It will detect your paired headset automatically.",
            ],
            footnote: "After pairing, enable Developer Mode in Settings › Privacy & Security on Vision Pro and restart if prompted.",
            showOpenXcode: true
        )
    }
}

struct DeveloperModeSheet: View {
    var body: some View {
        GuideSheet(
            title: "Enable Developer Mode",
            steps: [
                "On Vision Pro, open Settings › Privacy & Security › Developer Mode.",
                "Turn on Developer Mode and restart when prompted.",
                "Put on and unlock Vision Pro, then choose Turn On to confirm.",
                "Return to the installer. It will detect the change automatically.",
            ],
            footnote: "Developer Mode appears only after pairing Vision Pro with this Mac."
        )
    }
}
