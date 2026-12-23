import Foundation
import AppKit
import SwiftUI

enum Screen: Equatable {
    case setup, install, done
}

@MainActor
final class InstallerModel: ObservableObject {
    @Published var screen: Screen = .setup

    // Environment checks
    @Published var isRefreshing = false
    @Published var diskFreeGB: Double = 0
    @Published var xcode: XcodeInfo?
    @Published var xcodeProblem: String?
    @Published var xcodeAction: XcodeAction = .none
    @Published var sdkVersion: String?

    // Apple account / team
    @Published var teams: [Team] = []
    @Published var hasAccount = false
    @Published var selectedTeamID: String? {
        didSet {
            if let v = selectedTeamID { UserDefaults.standard.set(v, forKey: "HL2.selectedTeamID") }
        }
    }

    // Vision Pro
    @Published var headsets: [Headset] = []
    @Published var selectedHeadsetUDID: String? {
        didSet {
            if let v = selectedHeadsetUDID { UserDefaults.standard.set(v, forKey: "HL2.selectedHeadset") }
        }
    }

    // Guides
    @Published var showPairingGuide = false
    @Published var showDevModeGuide = false

    // visionOS platform download
    @Published var isDownloadingPlatform = false
    @Published var platformLines: [String] = []
    @Published var platformError: String?

    // Install
    @Published var isInstalling = false
    @Published var phase: InstallPhase = .prepare
    @Published var currentLine = ""
    @Published var logTail: [String] = []
    @Published var installError: String?
    @Published var result: InstallResult?

    private var timer: Timer?
    private var started = false

    // MARK: - Startup

    func begin() async {
        guard !started else { return }
        started = true
        await refreshAll()
        let t = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshLight() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Checks

    func refreshAll() async {
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if let vals = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let cap = vals.volumeAvailableCapacityForImportantUsage {
            diskFreeGB = Double(cap) / 1_000_000_000
        } else if let a = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
                  let n = a[.systemFreeSize] as? NSNumber {
            diskFreeGB = n.doubleValue / 1_000_000_000
        }

        let discovered = await Probes.discoverXcode()
        xcode = discovered.chosen
        xcodeProblem = nil
        xcodeAction = .none
        sdkVersion = nil

        if let x = discovered.chosen {
            if x.major < Probes.minXcodeMajor {
                xcodeProblem = "Update Xcode \(x.version) to version \(Probes.minXcodeMajor) or later."
                xcodeAction = .getXcode
            } else {
                let (licensed, firstLaunch) = await Probes.xcodeReadiness(x)
                if !licensed || !firstLaunch {
                    xcodeProblem = "Open Xcode, accept the license and complete setup."
                    xcodeAction = .openXcode
                } else {
                    sdkVersion = await Probes.visionOSSDK(x)
                }
            }
        } else {
            xcodeProblem = "Install Xcode \(Probes.minXcodeMajor) or later from the App Store."
            xcodeAction = .getXcode
        }

        let t = await Probes.teams()
        applyTeams(t)

        if let x = xcode, xcodeProblem == nil {
            headsets = await Probes.headsets(x)
        } else {
            headsets = []
        }
        applyHeadsetSelection()
    }

    /// The frequent (4 s) poll while the setup screen is up: account and
    /// headset state can change while the user is over in Xcode or on the
    /// headset. Xcode's install state changes rarely; "Check again" re-reads it.
    private func refreshLight() async {
        guard screen == .setup, !isRefreshing, !isDownloadingPlatform else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let t = await Probes.teams()
        applyTeams(t)
        if let x = xcode, xcodeProblem == nil {
            headsets = await Probes.headsets(x)
            applyHeadsetSelection()
        }
    }

    private func applyTeams(_ t: (teams: [Team], hasAccount: Bool)) {
        teams = t.teams
        hasAccount = t.hasAccount
        if let id = selectedTeamID, teams.contains(where: { $0.id == id }) { return }
        if let id = UserDefaults.standard.string(forKey: "HL2.selectedTeamID"),
           teams.contains(where: { $0.id == id }) {
            selectedTeamID = id
            return
        }
        if let id = ProcessInfo.processInfo.environment["HL2_INSTALLER_TEAM"],
           teams.contains(where: { $0.id == id }) {
            selectedTeamID = id
            return
        }
        selectedTeamID = (teams.first(where: { !$0.isFree }) ?? teams.first)?.id
    }

    private func applyHeadsetSelection() {
        if let u = selectedHeadsetUDID, let h = headsets.first(where: { $0.udid == u }) {
            if h.ready || !headsets.contains(where: { $0.ready }) { return }
        }
        if let saved = UserDefaults.standard.string(forKey: "HL2.selectedHeadset"),
           let h = headsets.first(where: { $0.udid == saved && $0.ready }) {
            selectedHeadsetUDID = h.udid
            return
        }
        selectedHeadsetUDID = (headsets.first(where: { $0.ready }) ?? headsets.first)?.udid
    }

    // MARK: - Derived display state

    var selectedTeam: Team? { teams.first { $0.id == selectedTeamID } }

    var selectedHeadset: Headset? {
        if let u = selectedHeadsetUDID, let h = headsets.first(where: { $0.udid == u }) { return h }
        return headsets.first(where: { $0.ready }) ?? headsets.first
    }

    var xcodeReady: Bool { xcode != nil && xcodeProblem == nil }
    var diskOK: Bool { diskFreeGB >= 5 }
    var bundleID: String? { selectedTeam.map { InstallerCore.bundleID(team: $0) } }

    var canContinue: Bool {
        xcodeReady && sdkVersion != nil && selectedTeam != nil
            && (selectedHeadset?.ready ?? false) && diskOK && !isDownloadingPlatform
    }

    var xcodeState: CheckState {
        if let x = xcode, x.major >= Probes.minXcodeMajor, xcodeProblem == nil { return .ok }
        return .missing
    }

    var xcodeDetail: String {
        if let x = xcode {
            if let problem = xcodeProblem { return "Xcode \(x.version): \(problem)" }
            return "Xcode \(x.version) is ready"
        }
        return xcodeProblem ?? "Xcode not found"
    }

    var xcodeActionTitle: String? {
        switch xcodeAction {
        case .getXcode: return "Get Xcode"
        case .openXcode: return "Open Xcode"
        case .none: return nil
        }
    }

    var sdkDetail: String {
        if let v = sdkVersion { return "visionOS SDK \(v) installed" }
        if isDownloadingPlatform { return "Installing visionOS support…" }
        return "Install the visionOS SDK in Xcode."
    }

    var accountState: CheckState { teams.isEmpty ? .missing : .ok }

    var accountDetail: String {
        if !teams.isEmpty { return "Available signing teams: \(teams.count)" }
        if hasAccount {
            return "No teams found. In Xcode › Settings › Accounts, select your Apple Account and download manual profiles."
        }
        return "Sign in under Xcode › Settings › Accounts. A free Apple Account works."
    }

    var headsetState: CheckState {
        guard let h = selectedHeadset else { return .missing }
        if h.ready { return .ok }
        return (h.paired && h.developerMode) ? .warning : .missing
    }

    var headsetDetail: String {
        guard let h = selectedHeadset else {
            return "No paired headset found. Connect both devices to the same Wi-Fi and pair them in Xcode."
        }
        if !h.paired { return "\(h.name) is not paired with this Mac." }
        if !h.developerMode { return "Enable Developer Mode on \(h.name)." }
        if !h.reachable { return "Put on and unlock \(h.name). Use the same Wi-Fi as this Mac." }
        if !h.ddiAvailable { return "Connecting to debugging services on \(h.name)…" }
        return "\(h.name) · visionOS \(h.osVersion)"
    }

    var headsetActionTitle: String? {
        guard let h = selectedHeadset else { return "How to pair" }
        if !h.paired { return "How to pair" }
        if !h.developerMode { return "Enable Developer Mode" }
        return nil
    }

    // MARK: - Actions

    func performXcodeAction() {
        switch xcodeAction {
        case .getXcode:
            if let url = URL(string: "macappstore://apps.apple.com/app/xcode/id497799835") {
                NSWorkspace.shared.open(url)
            }
        case .openXcode:
            openXcode()
        case .none:
            break
        }
    }

    func openXcode() {
        if let x = xcode {
            NSWorkspace.shared.open(URL(fileURLWithPath: x.appPath))
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Xcode.app"))
        }
    }

    func performHeadsetAction() {
        guard let h = selectedHeadset else {
            showPairingGuide = true
            return
        }
        if !h.paired { showPairingGuide = true }
        else if !h.developerMode { showDevModeGuide = true }
    }

    func downloadVisionOSSupport() {
        guard let x = xcode, !isDownloadingPlatform else { return }
        isDownloadingPlatform = true
        platformError = nil
        platformLines = []
        let env = ["DEVELOPER_DIR": x.developerDir]
        Task { [weak self] in
            let r = await Shell.stream("/usr/bin/xcodebuild", ["-downloadPlatform", "visionOS"],
                                       env: env) { line in
                Task { @MainActor in
                    guard let self, !line.isEmpty else { return }
                    self.platformLines.append(line)
                    if self.platformLines.count > 6 {
                        self.platformLines.removeFirst(self.platformLines.count - 6)
                    }
                }
            }
            await MainActor.run {
                self?.isDownloadingPlatform = false
                if r.status != 0 {
                    let tail = r.tailLines.suffix(4).joined(separator: "\n")
                    self?.platformError = "Could not install visionOS support. Try this command in Terminal:\nxcodebuild -downloadPlatform visionOS\n\(tail)"
                }
            }
            await self?.refreshAll()
        }
    }

    func openLog() {
        let url = InstallerCore.logURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Install

    func startInstall() {
        guard let team = selectedTeam, let headset = selectedHeadset, headset.ready,
              let xcode, xcodeReady, sdkVersion != nil else { return }

        let bid = InstallerCore.bundleID(team: team)
        isInstalling = true
        installError = nil
        result = nil
        phase = .prepare
        currentLine = ""
        logTail = []
        screen = .install

        Task { [weak self] in
            do {
                let res = try await InstallerCore.install(
                    team: team, headset: headset, bundleID: bid, xcode: xcode,
                    onPhase: { p in Task { @MainActor in self?.phase = p } },
                    onLine: { line in Task { @MainActor in self?.appendLog(line) } }
                )
                await MainActor.run {
                    self?.isInstalling = false
                    self?.result = res
                    self?.screen = .done
                }
            } catch {
                await MainActor.run {
                    self?.isInstalling = false
                    self?.installError = error.localizedDescription
                }
            }
        }
    }

    private func appendLog(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        currentLine = line
        logTail.append(line)
        if logTail.count > 120 { logTail.removeFirst(logTail.count - 120) }
    }
}
