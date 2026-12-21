import XCTest
@testable import SteamLauncherKit

final class BackgroundTests: XCTestCase {
    private func chunk(_ name: String) -> ChunkRequest {
        ChunkRequest(name: name, path: "depot/1/chunk/" + name, bytes: 100)
    }

    func testCheckpointExcludesStagedAndPreservesDepotRoutes() throws {
        let a = URL(string: "https://a.example/")!
        let b = URL(string: "https://b.example/")!
        var q = SteamQueue(id: UUID(), batches: [
            SteamBatch(servers: [b], chunks: [chunk("3")]),
            SteamBatch(servers: [a], chunks: [chunk("2"), chunk("1"), chunk("0")])
        ])
        let first = q.take(1, excluding: ["0"])
        XCTAssertEqual(first.first?.0.host, "a.example")
        XCTAssertEqual(first.first?.1.name, "1")
        var restored = try JSONDecoder().decode(SteamQueue.self, from: JSONEncoder().encode(q))
        let rest = restored.take(768, excluding: [])
        XCTAssertEqual(rest.map { $0.1.name }, ["2", "3"])
        XCTAssertEqual(rest.map { $0.0.host }, ["a.example", "b.example"])
        XCTAssertTrue(restored.take(1, excluding: []).isEmpty)
    }

    func testCannotLeaveSelectedHost() {
        let other = ChunkRequest(name: "test", path: "https://other.example/chunk", bytes: 100)
        var q = SteamQueue(id: UUID(), batches: [
            SteamBatch(servers: [URL(string: "https://a.example/")!], chunks: [other, chunk("../test")])
        ])
        XCTAssertTrue(q.take(10, excluding: []).isEmpty)
    }

    func testForegroundGateAndCancellation() async throws {
        let f = BackgroundChunkFetcher(root: FileManager.default.temporaryDirectory, sessionID: UUID().uuidString)
        f.setBackground(true)
        let wait = Task { try await f.waitForForeground() }
        try await Task.sleep(for: .milliseconds(50))
        wait.cancel()
        do { try await wait.value; XCTFail("Pause did not interrupt the wait") } catch is CancellationError {}
        f.setBackground(false)
        try await f.waitForForeground()
    }

    func testSystemDownload() async throws { try await systemDownload(restoring: false) }
    func testRestoredSystemQueue() async throws { try await systemDownload(restoring: true) }

    private func systemDownload(restoring: Bool) async throws {
        guard ProcessInfo.processInfo.environment["KL_TEST_SYSTEM_DOWNLOAD"] == "1" else {
            throw XCTSkip("Opt-in macOS background session integration test")
        }
        let id = "klepton.tests." + UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        defer { try? FileManager.default.removeItem(at: root) }
        let host = URL(string: "https://raw.githubusercontent.com/")!
        let request = ChunkRequest(name: "fixture", path: "glovebox-vr/glovebox/521e6a68d496768624c4fff17ba3be7d738fc7ef/LICENSE", bytes: 1100)
        let batches = [SteamBatch(servers: [host], chunks: [request])]
        let file = root.appendingPathComponent("queue.json")
        if restoring {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(SteamQueue(id: UUID(), batches: batches)).write(to: file)
        }
        let fetcher = BackgroundChunkFetcher(root: root, sessionID: id)
        if restoring {
            fetcher.setBackground(true)
            fetcher.activate()
        } else {
            try await fetcher.start(batches, onHost: { _ in })
            fetcher.setBackground(true)
        }
        for _ in 0..<100 {
            if fetcher.staged.names().contains("fixture") && !fetcher.snapshot().busy { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        fetcher.setBackground(false)
        await fetcher.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let data = try String(contentsOf: fetcher.staged.url("fixture"), encoding: .utf8)
        XCTAssertTrue(data.contains("MIT License"))
    }
}
