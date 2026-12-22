import Foundation

struct XcodeDiscovery: Sendable {
    var chosen: XcodeInfo?
    var all: [XcodeInfo]
}

/// Reads what the installer's checks are about, without changing anything.
enum Probes {
    static let minXcodeMajor = 26

    // MARK: - Xcode

    static func discoverXcode() async -> XcodeDiscovery {
        var paths = Set<String>()

        let selected = (await Shell.run("/usr/bin/xcode-select", ["-p"], timeout: 20)).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = "/Contents/Developer"
        if selected.hasSuffix(suffix) {
            let app = String(selected.dropLast(suffix.count))
            if !app.isEmpty { paths.insert(app) }
        }
        if let names = try? FileManager.default.contentsOfDirectory(atPath: "/Applications") {
            for n in names where n.hasPrefix("Xcode") && n.hasSuffix(".app") {
                paths.insert("/Applications/" + n)
            }
        }
        if let homeApps = try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/Applications") {
            for n in homeApps where n.hasPrefix("Xcode") && n.hasSuffix(".app") {
                paths.insert(NSHomeDirectory() + "/Applications/" + n)
            }
        }

        var all: [XcodeInfo] = []
        for p in paths {
            let info = p + "/Contents/Info.plist"
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: info)),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let v = plist["CFBundleShortVersionString"] as? String else { continue }
            all.append(XcodeInfo(appPath: p, version: v))
        }
        all.sort { $0.version.compare($1.version, options: .numeric) == .orderedDescending }

        func isBeta(_ p: String) -> Bool { p.lowercased().contains("beta") }

        if let s = all.first(where: { $0.appPath == String(selected.dropLast(suffix.count)) }), s.major >= minXcodeMajor {
            return XcodeDiscovery(chosen: s, all: all)
        }
        if let c = all.first(where: { $0.major >= minXcodeMajor && !isBeta($0.appPath) }) {
            return XcodeDiscovery(chosen: c, all: all)
        }
        if let c = all.first(where: { $0.major >= minXcodeMajor }) {
            return XcodeDiscovery(chosen: c, all: all)
        }
        return XcodeDiscovery(chosen: all.first, all: all)
    }

    static func xcodeReadiness(_ x: XcodeInfo) async -> (licensed: Bool, firstLaunchDone: Bool) {
        let env = ["DEVELOPER_DIR": x.developerDir]
        let lic = await Shell.run("/usr/bin/xcodebuild", ["-license", "check"], env: env, timeout: 60)
        let first = await Shell.run("/usr/bin/xcodebuild", ["-checkFirstLaunchStatus"], env: env, timeout: 60)
        return (lic.status == 0, first.status == 0)
    }

    static func visionOSSDK(_ x: XcodeInfo) async -> String? {
        let env = ["DEVELOPER_DIR": x.developerDir]
        let r = await Shell.run("/usr/bin/xcrun", ["--sdk", "xros", "--show-sdk-version"], env: env, timeout: 30)
        guard r.status == 0 else { return nil }
        let v = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    // MARK: - Xcode accounts / teams

    static func teams() async -> (teams: [Team], hasAccount: Bool) {
        let r = await Shell.run("/usr/bin/defaults", ["export", "com.apple.dt.Xcode", "-"], timeout: 20)
        guard r.status == 0, let data = r.output.data(using: .utf8),
              let prefs = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return ([], false) }

        var teams: [Team] = []
        if let byID = prefs["IDEProvisioningTeamByIdentifier"] as? [String: Any] {
            for case let list as [[String: Any]] in byID.values {
                for t in list {
                    guard let id = t["teamID"] as? String,
                          !teams.contains(where: { $0.id == id }) else { continue }
                    let free = (t["isFreeProvisioningTeam"] as? Bool) ?? true
                    let name = (t["teamName"] as? String) ?? id
                    teams.append(Team(id: id, name: name, isFree: free))
                }
            }
        }
        teams.sort {
            ($0.isFree ? 1 : 0, $0.name.lowercased()) < ($1.isFree ? 1 : 0, $1.name.lowercased())
        }

        var hasAccount = false
        if let lists = prefs["DVTDeveloperAccountManagerAppleIDLists"] as? [String: Any] {
            hasAccount = lists.values.contains { value in
                (value as? [Any])?.contains(where: isAccountEntry) ?? false
            }
        }
        return (teams, hasAccount)
    }

    private static func isAccountEntry(_ entry: Any) -> Bool {
        switch entry {
        case let s as String:
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case let d as [String: Any]:
            return d.values.contains(where: isAccountEntry)
        case let a as [Any]:
            return a.contains(where: isAccountEntry)
        case is NSNumber, is Bool, is Date:
            return false
        default:
            return true
        }
    }

    // MARK: - Vision Pro

    static func headsets(_ x: XcodeInfo) async -> [Headset] {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hl2vp-devicectl-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let env = ["DEVELOPER_DIR": x.developerDir]
        let r = await Shell.run("/usr/bin/xcrun",
                                ["devicectl", "list", "devices", "--json-output", tmp.path],
                                env: env, timeout: 30)
        guard r.status == 0,
              let data = try? Data(contentsOf: tmp),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let devices = result["devices"] as? [[String: Any]] else { return [] }

        var out: [Headset] = []
        for d in devices {
            let hp = d["hardwareProperties"] as? [String: Any] ?? [:]
            let dp = d["deviceProperties"] as? [String: Any] ?? [:]
            let cp = d["connectionProperties"] as? [String: Any] ?? [:]
            guard (hp["platform"] as? String) == "visionOS",
                  (cp["transportType"] as? String) != "sameMachine" else { continue }
            var h = Headset(
                id: d["identifier"] as? String ?? "",
                udid: hp["udid"] as? String ?? "",
                name: dp["name"] as? String ?? "Apple Vision Pro",
                osVersion: dp["osVersionNumber"] as? String ?? "?",
                paired: (cp["pairingState"] as? String) == "paired",
                developerMode: (dp["developerModeStatus"] as? String) == "enabled",
                reachable: (cp["tunnelState"] as? String) == "connected",
                ddiAvailable: (dp["ddiServicesAvailable"] as? Bool) == true
            )
            if h.paired && !(h.reachable && h.developerMode && h.ddiAvailable) {
                h = await refresh(h, xcode: x)
            }
            out.append(h)
        }
        return out
    }

    private static func refresh(_ h0: Headset, xcode: XcodeInfo) async -> Headset {
        var h = h0
        if let info = await deviceInfo("details", device: h.id, xcode: xcode, timeout: 10),
           let dp = info["deviceProperties"] as? [String: Any],
           let cp = info["connectionProperties"] as? [String: Any] {
            if let dm = dp["developerModeStatus"] as? String { h.developerMode = dm == "enabled" }
            if (cp["tunnelState"] as? String) == "connected" { h.reachable = true }
            h.ddiAvailable = (dp["ddiServicesAvailable"] as? Bool) == true
        }
        if h.developerMode && h.reachable && !h.ddiAvailable {
            if let info = await deviceInfo("ddiServices", device: h.id, xcode: xcode, timeout: 30),
               let meta = info["ddiMetadata"] as? [String: Any] {
                h.ddiAvailable = (meta["isUsable"] as? Bool) == true
            }
        }
        return h
    }

    private static func deviceInfo(_ what: String, device: String, xcode: XcodeInfo,
                                   timeout: Int) async -> [String: Any]? {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("hl2vp-deviceinfo-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let env = ["DEVELOPER_DIR": xcode.developerDir]
        let r = await Shell.run("/usr/bin/xcrun",
                                ["devicectl", "device", "info", what, "--device", device,
                                 "--timeout", String(timeout), "--json-output", tmp.path],
                                env: env, timeout: TimeInterval(timeout + 20))
        guard r.status == 0, let data = try? Data(contentsOf: tmp),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any] else { return nil }
        return result
    }
}
