import Foundation

enum CLI {
    static func runCheck() async {
        let d = await Probes.discoverXcode()
        if let x = d.chosen {
            print("xcode: \(x.appPath) (\(x.version))")
            if x.major < Probes.minXcodeMajor {
                print("  ! too old (need \(Probes.minXcodeMajor)+)")
            }
            let (licensed, first) = await Probes.xcodeReadiness(x)
            print("license: \(licensed ? "ok" : "missing"), firstLaunch: \(first ? "ok" : "missing")")
            let sdk = await Probes.visionOSSDK(x)
            print("visionOS SDK: \(sdk ?? "missing")")
        } else {
            print("xcode: missing")
        }

        let t = await Probes.teams()
        print("account: \(t.hasAccount ? "signed in" : "not signed in")")
        print("teams: \(t.teams.map { "\($0.name) (\($0.id)) free=\($0.isFree)" }.joined(separator: "; "))")

        if let x = d.chosen, x.major >= Probes.minXcodeMajor {
            let hs = await Probes.headsets(x)
            if hs.isEmpty { print("headset: none") }
            for h in hs {
                print("headset: \(h.name) [\(h.udid)] paired=\(h.paired) dm=\(h.developerMode) reachable=\(h.reachable) ddi=\(h.ddiAvailable) ready=\(h.ready)")
            }
        }
        print("payload: \(InstallerCore.payloadVersion() ?? "missing")")
    }

    static func runInstall() async -> Int32 {
        let d = await Probes.discoverXcode()
        guard let x = d.chosen, x.major >= Probes.minXcodeMajor else {
            print("no usable Xcode")
            return 1
        }
        let t = await Probes.teams()
        let envTeam = ProcessInfo.processInfo.environment["HL2_INSTALLER_TEAM"]
        guard let team = t.teams.first(where: { $0.id == envTeam })
            ?? t.teams.first(where: { !$0.isFree }) ?? t.teams.first else {
            print("no Apple team found in Xcode")
            return 1
        }
        let hs = await Probes.headsets(x)
        guard let headset = hs.first(where: { $0.ready }) else {
            print("no paired Vision Pro with Developer Mode on")
            return 1
        }
        let bid = InstallerCore.bundleID(team: team)
        print("team \(team.id), bundle \(bid), headset \(headset.name) [\(headset.udid)]")

        do {
            let res = try await InstallerCore.install(
                team: team, headset: headset, bundleID: bid, xcode: x,
                onPhase: { print("[\($0.rawValue)]") },
                onLine: { print($0) }
            )
            print("DONE app=\(res.appPath) bundle=\(res.bundleID) launched=\(res.launched)")
            return 0
        } catch {
            print("ERROR: \(error.localizedDescription)")
            return 1
        }
    }
}
