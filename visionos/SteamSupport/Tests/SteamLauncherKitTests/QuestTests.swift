import XCTest
@testable import SteamLauncherKit

final class QuestTests: XCTestCase {
    func testIndex() throws {
        let index = try QuestResources.index()
        var paths = Set<String>()
        for block in index.blocks {
            XCTAssertTrue(["xz", "raw", "zip"].contains(block.codec))
            XCTAssertLessThanOrEqual(block.offset + block.length, QuestResources.bytes)
            for entry in block.files {
                XCTAssertTrue(paths.insert(entry.path).inserted)
                XCTAssertTrue(entry.path.hasPrefix("HL2Extras/tree/") || entry.path.hasPrefix("HL2Campaigns/"))
                XCTAssertFalse(entry.path.contains(".."))
                XCTAssertFalse(["so", "dll", "dex", "dylib", "exe"].contains((entry.path as NSString).pathExtension))
            }
        }
        XCTAssertEqual(paths.count, 8298)
    }

    func testRejectInvalidImport() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertThrowsError(try QuestResources.install(from: file, into: file) { _ in })
        XCTAssertEqual(try Data(contentsOf: file), Data([1]))
    }

    func testEnsureMountsCRLF() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let info = dir.appendingPathComponent("gameinfo.txt")
        let stock = "\"GameInfo\"\r\n{\r\n\tgame\t\"Half-Life 2\"\r\n\tSearchPaths\r\n\t{\r\n\t\tgame+mod\thl2/custom/*\r\n\t}\r\n}\r\n"
        try Data(stock.utf8).write(to: info)
        let mounts = ["|gameinfo_path|../hl2quest_anniversary_demo1",
                      "|gameinfo_path|../hl2quest_modern_weapons/abc/files"]
        try HL2Content.ensureMounts(gameinfo: info, mounts: mounts)
        let once = try String(contentsOf: info, encoding: .utf8)
        XCTAssertTrue(once.contains("\r\n"))
        XCTAssertFalse(once.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
        for mount in mounts { XCTAssertTrue(once.contains("Game\t\"\(mount)\"")) }
        try HL2Content.ensureMounts(gameinfo: info, mounts: mounts)
        XCTAssertEqual(try String(contentsOf: info, encoding: .utf8), once)
    }

    func testAnniversaryArgsMerge() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let root = dir.appendingPathComponent("android-files/srceng")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let env = dir.appendingPathComponent("klepton-env.txt")
        try Data("KL_TRACE=1\nKL_SDL2_ARGS=+mat_anniversary_visuals 0 -game episodic\n".utf8).write(to: env)
        try HL2Content.ensureAnniversaryArgs(root: root)
        let text = try String(contentsOf: env, encoding: .utf8)
        XCTAssertTrue(text.contains("KL_TRACE=1"))
        XCTAssertTrue(text.contains("-game episodic"))
        let line = text.split(whereSeparator: \.isNewline).first { $0.hasPrefix("KL_SDL2_ARGS=") }.map(String.init) ?? ""
        XCTAssertTrue(line.contains("+hl2_anniversary_resources 1"))
        XCTAssertTrue(line.contains("+mat_anniversary_visuals 1"))
        XCTAssertFalse(line.contains("+mat_anniversary_visuals 0"))
        XCTAssertTrue(line.contains("+mat_anniversary_bicubic 1"))
    }

    func testExtrasRepairsTruncatedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let root = dir.appendingPathComponent("android-files/srceng")
        let extras = dir.appendingPathComponent("extras")
        let staged = extras.appendingPathComponent("tree/overlay/data.txt")
        try fm.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("hl2"), withIntermediateDirectories: true)
        try Data("AAAA".utf8).write(to: staged)
        try Data("v1".utf8).write(to: extras.appendingPathComponent("version"))
        try Data("|gameinfo_path|../overlay\n".utf8).write(to: extras.appendingPathComponent("mounts.txt"))
        try Data("SearchPaths\n{\n}\n".utf8).write(to: root.appendingPathComponent("hl2/gameinfo.txt"))
        try HL2Content.provisionExtras(root: root, extras: extras)
        let installed = root.appendingPathComponent("overlay/data.txt")
        XCTAssertEqual(try String(contentsOf: installed, encoding: .utf8), "AAAA")
        XCTAssertTrue(try String(contentsOf: root.appendingPathComponent("hl2/gameinfo.txt"), encoding: .utf8)
            .contains("Game\t\"|gameinfo_path|../overlay\""))
        // A truncated file must not be hidden by the up-to-date marker.
        try Data("BB".utf8).write(to: installed)
        try HL2Content.provisionExtras(root: root, extras: extras)
        XCTAssertEqual(try String(contentsOf: installed, encoding: .utf8), "AAAA")
        let env = dir.appendingPathComponent("klepton-env.txt")
        XCTAssertTrue(try String(contentsOf: env, encoding: .utf8).contains("+hl2_anniversary_resources 1"))
    }

    func testAPK() throws {
        guard let apk = ProcessInfo.processInfo.environment["KL_QUEST_APK"] else { throw XCTSkip("Set KL_QUEST_APK") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try QuestResources.install(from: URL(fileURLWithPath: apk), into: dir.appendingPathComponent("VR")) { _ in }
        let vr = dir.appendingPathComponent("VR")
        XCTAssertTrue(QuestResources.ready(at: vr))
        let root = dir.appendingPathComponent("android-files/srceng")
        let fm = FileManager.default
        let games: Set<String> = ["hl2", "episodic", "ep2"]
        for game in games {
            let folder = root.appendingPathComponent(game)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("SearchPaths\n{\n}\n".utf8).write(to: folder.appendingPathComponent("gameinfo.txt"))
        }
        try HL2Content.provision(games, root: root, campaigns: vr.appendingPathComponent("HL2Campaigns"))
        for _ in 0..<2 {
            try HL2Content.provisionExtras(root: root, extras: vr.appendingPathComponent("HL2Extras"))
        }
        for game in games {
            let folder = root.appendingPathComponent(game)
            let info = try String(contentsOf: folder.appendingPathComponent("gameinfo.txt"), encoding: .utf8)
            XCTAssertEqual(info.components(separatedBy: "hl2quest_modern_weapons").count, 2)
            XCTAssertTrue(fm.fileExists(atPath: folder.appendingPathComponent("custom/hl2quest_pcvr_campaign/scenes/scenes.image").path))
        }
        // Regression: extras used to be skipped silently when the enumerator
        // returned /private/var/... for an Application Support (/var/...)
        // source tree.
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(
            "hl2quest_anniversary_demo1/shaders/fxc/anniv_cable_ps20b.vcs").path))
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(
            "hl2/models/weapons/vr_pistol.phy").path))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(".klepton-extras"), encoding: .utf8), QuestResources.digest)
    }
}
