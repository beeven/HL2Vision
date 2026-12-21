import XCTest
@testable import SteamLauncherKit

final class HL2Tests: XCTestCase {
    func testRegions() throws {
        let cells = try SteamCell.load()
        XCTAssertEqual(Set(cells.map(\.id)).count, cells.count)
        XCTAssertTrue(cells.contains { $0.name.contains("Guangzhou") && $0.countrycode == "CN" })
        XCTAssertFalse(cells.contains { $0.id == 0 })
    }

    func testParts() {
        XCTAssertEqual(HL2Content.required("hl2").flatMap(\.depots), [221])
        XCTAssertEqual(HL2Content.required("episodic").flatMap(\.depots), [221,389,380])
        XCTAssertEqual(HL2Content.required("ep2").flatMap(\.depots), [221,389,380,420])
        XCTAssertTrue(HL2Content.required("unknown").isEmpty)
        let base = HL2Content.parts[0]
        for path in ["hl2/../cfg", "/hl2/file", "hl2/bin/lib.so", "hl2/save/file", "ep2/file"] {
            XCTAssertFalse(HL2Content.valid(path, for: base))
        }
        XCTAssertTrue(HL2Content.valid("platform/resource/test.res", for: base))
    }

    func testManualInstallAndDamagedReceipt() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let base = HL2Content.parts[0]
        XCTAssertTrue(HL2Content.scan(root).isEmpty)
        for path in base.markers + ["gameinfo.txt"] {
            let url = root.appendingPathComponent("hl2/" + path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: url)
        }
        XCTAssertEqual(HL2Content.scan(root), ["hl2"])
        let index = HL2Content.receipt(base, in: root)
        try Data("{}".utf8).write(to: index)
        XCTAssertTrue(HL2Content.scan(root).isEmpty)
        let file = "hl2/hl2_misc_dir.vpk"
        try JSONEncoder().encode([file: 1]).write(to: index)
        XCTAssertEqual(HL2Content.scan(root), ["hl2"])
        try Data().write(to: root.appendingPathComponent(file))
        XCTAssertTrue(HL2Content.scan(root).isEmpty)
        try fm.removeItem(at: root.appendingPathComponent(file))
        XCTAssertTrue(HL2Content.scan(root).isEmpty)
    }
}

extension HL2Tests {
    // Optional live integration check. No account, license or depot keys.
    func testSteamDirectory() async throws {
        guard ProcessInfo.processInfo.environment["KL_TEST_STEAM_DIRECTORY"] == "1" else {
            throw XCTSkip("Set KL_TEST_STEAM_DIRECTORY=1 for the live Steam directory check")
        }
        let cm = CMClient()
        defer { Task { await cm.disconnect() } }
        try await cm.connect()
        let info = try await cm.logonAnonymous()
        let apps = SteamApps(cm: cm)
        let servers = try await apps.contentServers(cellID: info.cellID)
        XCTAssertFalse(servers.isEmpty)
        let guangzhou = try XCTUnwrap(SteamCell.load().first { $0.name == "China - Guangzhou" })
        for cell: UInt32 in [guangzhou.id, 33, 32, 1] {
            let all = try await apps.contentServers(cellID: cell, maxServers: 100)
            let exact = HL2Content.eligible(all, app: 220, selected: cell)
            XCTAssertTrue(exact.allSatisfy { $0.cellID == cell })
            print("Steam cell", cell, "candidates", all.count, "exact", exact.count, exact.first?.host ?? "unavailable")
        }
        for part in HL2Content.parts {
            let app = try await apps.appInfo(part.app)
            for id in part.depots {
                XCTAssertNotNil(app.depots.first { $0.id == id }?.publicManifest)
            }
        }
    }
}

extension HL2Tests {
    func testNoCrossCellFallback() {
        var tokyo = ContentServer()
        tokyo.cellID = 32
        tokyo.host = "tokyo.example"
        var hk = tokyo
        hk.cellID = 33
        hk.host = "hk.example"
        hk.allowedAppIDs = [220]
        let all = [tokyo, hk]
        XCTAssertEqual(HL2Content.eligible(all, app: 220, selected: 33), [hk])
        XCTAssertEqual(HL2Content.eligible(all, app: 220, selected: nil), all)
        XCTAssertTrue(HL2Content.eligible(all, app: 380, selected: 33).isEmpty)
        XCTAssertTrue(HL2Content.eligible(all, app: 220, selected: 148).isEmpty)
        hk.https = "unavailable"
        XCTAssertTrue(HL2Content.eligible([hk], app: 220, selected: 33).isEmpty)
    }

    func testRestoreFailurePolicy() {
        XCTAssertFalse(SteamSessionStore.invalidatesSession(SteamError.disconnected))
        XCTAssertFalse(SteamSessionStore.invalidatesSession(SteamError.timeout("Steam logon")))
        XCTAssertFalse(SteamSessionStore.invalidatesSession(SteamError.result(.accessDenied, "License list")))
        XCTAssertTrue(SteamSessionStore.invalidatesSession(SteamError.result(.expired, "Steam logon")))
        XCTAssertTrue(SteamSessionStore.invalidatesSession(SteamError.result(.invalidPassword, "Steam logon")))
    }

    func testKeychainRoundTrip() throws {
        let store = SteamSessionStore(service: "klepton.tests." + UUID().uuidString)
        defer { try? store.clear() }
        let initial = SteamCredentials(accountName: "fixture", refreshToken: "dummy")
        let update = SteamCredentials(accountName: "fixture", refreshToken: "dummy2", guardData: "guard")
        do {
            let before = try store.load()
            XCTAssertNil(before)
            try store.save(initial)
            XCTAssertEqual(try store.load(), initial)
            try store.save(update)
            XCTAssertEqual(try store.load(), update)
            try store.clear()
            XCTAssertNil(try store.load())
        } catch let error as NSError where error.code == -34018 {
            throw XCTSkip("Keychain requires a signed test runner with an access group")
        }
    }
}

extension HL2Tests {
    func testSoundCacheChangesDoNotInvalidateSteamReceipt() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent("hl2"), withIntermediateDirectories: true)
        let pak = "hl2/hl2_misc_dir.vpk"
        let cache = "hl2/hl2_sound_misc.vpk.sound.cache"
        let voice = "hl2/hl2_sound_vo_english.vpk.sound.cache"
        try Data([1]).write(to: root.appendingPathComponent(pak))
        try Data([2,3]).write(to: root.appendingPathComponent(cache))
        let receipt = [pak: 1, cache: 17859956, voice: 839933]
        try JSONEncoder().encode(receipt).write(to: HL2Content.receipt(HL2Content.parts[0], in: root))
        XCTAssertEqual(HL2Content.scan(root), ["hl2"])
        try fm.removeItem(at: root.appendingPathComponent(pak))
        XCTAssertTrue(HL2Content.scan(root).isEmpty)
    }

    func testCampaignInstallAndUpdate() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        let root = tmp.appendingPathComponent("srceng")
        let source = tmp.appendingPathComponent("HL2Campaigns")
        for game in ["hl2", "episodic", "ep2"] {
            let dir = source.appendingPathComponent(game)
            try fm.createDirectory(at: dir.appendingPathComponent("maps"), withIntermediateDirectories: true)
            try fm.createDirectory(at: dir.appendingPathComponent("scenes"), withIntermediateDirectories: true)
            try Data([1]).write(to: dir.appendingPathComponent("scenes/scenes.image"))
            try Data([1]).write(to: dir.appendingPathComponent("version"))
        }
        try HL2Content.provision(["hl2"], root: root, campaigns: source)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("ep2").path))
        let version = root.appendingPathComponent("hl2/custom/hl2quest_pcvr_campaign/version")
        let before = try version.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        try HL2Content.provision(["hl2"], root: root, campaigns: source)
        XCTAssertTrue(before?.isEqual(try version.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier) == true)
        try Data([2]).write(to: source.appendingPathComponent("hl2/version"))
        try HL2Content.provision(["hl2","episodic","ep2"], root: root, campaigns: source)
        XCTAssertEqual(try Data(contentsOf: version), Data([2]))
        for game in ["hl2","episodic","ep2"] {
            XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("\(game)/custom/hl2quest_pcvr_campaign/scenes/scenes.image").path))
        }
    }

    func testLocalReceiptReplay() throws {
        guard let fixture = ProcessInfo.processInfo.environment["KL_HL2_TEST_ROOT"] else {
            throw XCTSkip("Set KL_HL2_TEST_ROOT to replay a local installed game directory")
        }
        XCTAssertTrue(HL2Content.scan(URL(fileURLWithPath: fixture)).contains("hl2"))
    }
}
