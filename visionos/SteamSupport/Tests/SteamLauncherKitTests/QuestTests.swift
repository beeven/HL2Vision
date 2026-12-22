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
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(".klepton-extras"), encoding: .utf8), QuestResources.digest)
    }
}
