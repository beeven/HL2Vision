import Foundation

/// Everything the installer does after the user presses "install". No SwiftUI
/// here: the window and the `--install` command line both call this.
enum InstallerCore {
    static let productName = "KleptonHalfLife2VR"
    static let targetName = "hl2"
    static let displayAppName = "Half Life 2"

    /// `make -s guestlibs-list LIBS=hl2/lib/arm64-v8a` at packaging time.
    static let hl2GuestLibs = "libGameUI libSDL2 libServerBrowser libc++_shared libclient libclient_episodic libclient_portal libclient_portal2 libdatacache libdxvk_d3d9 libengine libfilesystem_stdio libinputsystem liblauncher libmaterialsystem libopenxr_loader libscenefilecache libserver libserver_episodic libserver_portal libserver_portal2 libshaderapidx9 libsoundemittersystem libsourcevr libstdshader_dx9 libsteam_api libstudiorender libtier0 libvaudio_minimp3 libvaudio_opus libvgui2 libvguimatsurface libvideo_bink libvideo_services libvphysics libvscript libvstdlib libvtex_dll libzstd-jni-1.5.7-6"

    static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("HL2VisionInstaller", isDirectory: true)
    }
    static var sourceRoot: URL { appSupportDir.appendingPathComponent("src", isDirectory: true) }
    static var logURL: URL { appSupportDir.appendingPathComponent("install.log") }

    static func payloadURL() -> URL? {
        Bundle.main.resourceURL?.appendingPathComponent("payload", isDirectory: true)
    }

    static func payloadVersion() -> String? {
        guard let p = payloadURL()?.appendingPathComponent("PAYLOAD_VERSION") else { return nil }
        return try? String(contentsOf: p, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func payloadInstalled() -> Bool {
        guard let want = payloadVersion(), !want.isEmpty else { return false }
        let stamp = sourceRoot.appendingPathComponent(".payload-version")
        let have = (try? String(contentsOf: stamp, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return have == want
    }

    /// The App ID a team's build gets. One per team: an App ID can be
    /// registered to exactly one team, so an unscoped id fails for the second
    /// person to build (see targets.py's bundle_for).
    static func bundleScope(team: Team) -> String {
        "hl2vp-" + team.id.lowercased()
    }

    static func bundleID(team: Team) -> String {
        if let o = ProcessInfo.processInfo.environment["HL2_INSTALLER_BUNDLE_ID"], !o.isEmpty { return o }
        return bundleScope(team: team) + ".dev.klepton.target." + targetName
    }

    // MARK: - Payload

    /// Copies the bundled source + prebuilt runtime/guest frameworks to
    /// Application Support on first run (or when the installer is updated).
    static func preparePayload(onPhase: @escaping @Sendable (InstallPhase) -> Void,
                               onLine: @escaping @Sendable (String) -> Void) async throws {
        guard let payload = payloadURL(),
              FileManager.default.fileExists(atPath: payload.path) else {
            throw InstallerError("The installer is missing its source and runtime files. Download a fresh copy.")
        }
        if payloadInstalled() { return }

        onPhase(.prepare)
        onLine("Copying files to \(sourceRoot.path) (about 250 MB on first use)…")
        try FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: sourceRoot.path) {
            try? FileManager.default.removeItem(at: sourceRoot)
        }
        let r = await Shell.stream("/usr/bin/ditto", [payload.path, sourceRoot.path], onLine: onLine)
        guard r.status == 0 else {
            throw InstallerError("Could not copy installation files.\n" + r.tailLines.joined(separator: "\n"))
        }
        if let v = payloadVersion() {
            try? v.write(to: sourceRoot.appendingPathComponent(".payload-version"),
                         atomically: true, encoding: .utf8)
        }
        onLine("Installation files are ready.")
    }

    // MARK: - Install

    static func install(team: Team, headset: Headset, bundleID: String, xcode: XcodeInfo,
                        onPhase: @escaping @Sendable (InstallPhase) -> Void,
                        onLine: @escaping @Sendable (String) -> Void) async throws -> InstallResult {
        try await preparePayload(onPhase: onPhase, onLine: onLine)

        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        let logHandle = prepareLog()
        defer { try? logHandle.close() }

        func log(_ line: String) {
            logHandle.write(Data((line + "\n").utf8))
            onLine(line)
        }

        let visionos = sourceRoot.appendingPathComponent("visionos", isDirectory: true)
        guard FileManager.default.fileExists(
            atPath: visionos.appendingPathComponent("gen_xcodeproj.py").path) else {
            throw InstallerError("Missing installation file: visionos/gen_xcodeproj.py")
        }

        // The environment gen_xcodeproj.py and xcodebuild share.
        var env: [String: String] = [
            "DEVELOPER_DIR": xcode.developerDir,
            "KLEPTON_TARGET": targetName,
            "KLEPTON_TEAM": team.id,
            // Not needed for HL2Quest, and a capability that must be granted:
            // an unverified extra failing the whole signing step is not worth it.
            "KLEPTON_LOW_LATENCY": "0",
            "KLEPTON_ENTITLEMENTS": "1",
            // Free Personal Teams cannot have extended virtual addressing.
            "KLEPTON_EVA": team.isFree ? "0" : "1",
            // The guest library list gen_xcodeproj.py would otherwise ask
            // `make guestlibs-list` for; the payload has the translated
            // xcframeworks, not the guest .so tree (see targets.py).
            "KLEPTON_LIBS": hl2GuestLibs,
        ]
        let envOverride = ProcessInfo.processInfo.environment["HL2_INSTALLER_BUNDLE_ID"] ?? ""
        if !envOverride.isEmpty || bundleID != Self.bundleID(team: team) {
            env["KLEPTON_BUNDLE_ID"] = bundleID
        } else {
            env["KLEPTON_BUNDLE_SCOPE"] = bundleScope(team: team)
        }

        onPhase(.generate)
        log("$ KLEPTON_TEAM=\(team.id) KLEPTON_BUNDLE_ID=\(bundleID) gen_xcodeproj.py")
        let gen = await Shell.stream("/usr/bin/xcrun", ["python3", "gen_xcodeproj.py"],
                                     env: env, cwd: visionos, onLine: log)
        guard gen.status == 0 else {
            throw InstallerError("Could not generate the Xcode project.\n" + gen.tailLines.joined(separator: "\n"))
        }

        onPhase(.build)
        let derived = visionos.appendingPathComponent("build/dd-installer", isDirectory: true)
        let project = visionos.appendingPathComponent("KleptonHalfLife2VR.xcodeproj")

        func buildArgs(destination: String, registerDevice: Bool) -> [String] {
            var a = [
                "-project", project.path,
                "-scheme", productName,
                "-configuration", "Release",
                "-destination", destination,
                "-derivedDataPath", derived.path,
                "-allowProvisioningUpdates",
            ]
            if registerDevice { a.append("-allowProvisioningDeviceRegistration") }
            a += [
                "CODE_SIGN_STYLE=Automatic",
                "DEVELOPMENT_TEAM=\(team.id)",
                "build",
            ]
            return a
        }

        log("$ xcodebuild -project KleptonHalfLife2VR.xcodeproj -scheme \(productName) -configuration Release -destination 'platform=visionOS,id=\(headset.udid)' ... build")
        var build = await Shell.stream("/usr/bin/xcodebuild",
                                       buildArgs(destination: "platform=visionOS,id=\(headset.udid)",
                                                 registerDevice: true),
                                       env: env, cwd: visionos, onLine: log)
        if build.status != 0 {
            let o = build.output
            let destinationProblem = o.contains("Unable to find a destination")
                || o.contains("is not available")
                || o.contains("Unable to find a device")
                || o.contains("does not match")
            if destinationProblem {
                log("Vision Pro is unreachable. Trying a generic visionOS build for an already registered device…")
                build = await Shell.stream("/usr/bin/xcodebuild",
                                           buildArgs(destination: "generic/platform=visionOS",
                                                     registerDevice: false),
                                           env: env, cwd: visionos, onLine: log)
            }
        }
        guard build.status == 0 else {
            throw InstallerError("The Xcode build failed.\n" + usefulErrors(build.output))
        }

        let app = locateBuiltApp(derived: derived)
        guard let app else {
            throw InstallerError("The build succeeded, but \(productName).app was not found in \(derived.path).")
        }
        log("Built \(app.path)")

        onPhase(.install)
        log("$ xcrun devicectl device install app --device \(headset.id) …")
        let install = await Shell.stream("/usr/bin/xcrun",
                                         ["devicectl", "device", "install", "app",
                                          "--device", headset.id, app.path],
                                         env: ["DEVELOPER_DIR": xcode.developerDir], onLine: log)
        guard install.status == 0 else {
            throw InstallerError("Could not install on Vision Pro.\n" + usefulErrors(install.output))
        }

        onPhase(.launch)
        log("$ xcrun devicectl device process launch --device \(headset.id) --terminate-existing \(bundleID)")
        let launch = await Shell.stream("/usr/bin/xcrun",
                                        ["devicectl", "device", "process", "launch",
                                         "--device", headset.id, "--terminate-existing", bundleID],
                                        env: ["DEVELOPER_DIR": xcode.developerDir],
                                        timeout: 25, onLine: log)
        if launch.status != 0 {
            log("The app is installed. Open “\(displayAppName)” from Home View on Vision Pro.")
        }

        onPhase(.done)
        log("Done.")
        return InstallResult(appPath: app.path, bundleID: bundleID, launched: launch.status == 0)
    }

    private static func prepareLog() -> FileHandle {
        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        let path = logURL.path
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path) ?? FileHandle.nullDevice
    }

    private static func locateBuiltApp(derived: URL) -> URL? {
        let products = derived.appendingPathComponent("Build/Products", isDirectory: true)
        for config in ["Release-xros", "Debug-xros"] {
            let url = products.appendingPathComponent("\(config)/\(productName).app", isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private static func usefulErrors(_ output: String) -> String {
        let errors = output.split(separator: "\n").map(String.init)
            .filter { $0.contains("error:") || $0.localizedCaseInsensitiveContains("failed")
                || $0.localizedCaseInsensitiveContains("denied") || $0.contains("cannot") }
        if !errors.isEmpty {
            return errors.suffix(6).joined(separator: "\n")
        }
        return output.split(separator: "\n").suffix(10).joined(separator: "\n")
    }
}
