import Foundation
import CryptoKit
import Compression

/// The signed index maps data-only file ranges inside one exact APK. Offsets
/// into XZ streams refer to uncompressed tar members. No APK path, executable
/// or dynamic library is used to decide what gets installed.
public enum QuestResources {
    public static let url = URL(string: "https://github.com/alferiko/half-life-2-stanalone-quest-releases/releases/download/1.03.5/HL2VR-Standalone-1.03.5.apk")!
    public static let bytes = 760730019
    static let digest = "acb6a847f86cd326c672d1fc119b20341cfafbc15880d7b7460469680110bdf9"
    public static let directory = URL.applicationSupportDirectory.appendingPathComponent("HL2Quest")
    public static let resources = directory.appendingPathComponent("Resources")
    public static let apk = directory.appendingPathComponent("1.03.5.apk")
    private static let fm = FileManager.default
    private typealias Failure = HL2Content.Failure
    struct Index: Decodable {
        struct Entry: Decodable {
            let path, sha: String
            let start, size: Int
        }
        struct Block: Decodable {
            let offset, length: Int
            let codec: String
            let files: [Entry]
        }
        let sha: String
        let blocks: [Block]
        let metadata: [String: String]
    }

    static func index() throws -> Index {
        guard let url = Bundle.module.resourceURL?.appendingPathComponent("QuestIndex.deflate") else {
            throw Failure("Missing HL2Quest index.")
        }
        let data = try NSData(contentsOf: url).decompressed(using: .zlib)
        let index = try JSONDecoder().decode(Index.self, from: data as Data)
        guard index.sha == digest else { throw Failure("Wrong HL2Quest index.") }
        return index
    }

    public static func ready(at folder: URL = resources) -> Bool {
        let marker = folder.appendingPathComponent("HL2Extras/version")
        return (try? String(contentsOf: marker, encoding: .utf8)) == digest &&
            fm.fileExists(atPath: folder.appendingPathComponent("HL2Extras/tree/hl2").path) &&
            HL2Content.parts.allSatisfy {
                fm.fileExists(atPath: folder.appendingPathComponent("HL2Campaigns/\($0.folder)/scenes/scenes.image").path)
            }
    }

    public static func prepareDirectory() throws {
        var dir = directory
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
    }

    public static func install(from source: URL, into target: URL = resources,
                               progress: (Double) -> Void) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let mismatch = Failure("Use the original HL2VR-Standalone-1.03.5.apk.")
        guard try input.seekToEnd() == bytes else { throw mismatch }
        try input.seek(toOffset: 0)
        var hash = SHA256()
        while let data = try input.read(upToCount: 1 << 20), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        guard Data(hash.finalize()).hex == digest else { throw mismatch }
        let plan = try index()
        let work = target.deletingLastPathComponent().appendingPathComponent(".quest-unpacking")
        if fm.fileExists(atPath: work.path) { try fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let total = plan.blocks.reduce(0) { $0 + $1.length }
        var done = 0
        for block in plan.blocks {
            try Task.checkCancellation()
            try autoreleasepool {
                try extract(block, from: input, to: work)
            }
            done += block.length
            progress(Double(done) / Double(total))
        }
        for (name, value) in plan.metadata {
            try Data(value.utf8).write(to: work.appendingPathComponent(name))
        }
        guard ready(at: work) else { throw Failure("Incomplete HL2Quest resources.") }
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: work, options: .usingNewMetadataOnly)
        } else {
            try fm.moveItem(at: work, to: target)
        }
    }

    private static func extract(_ block: Index.Block, from input: FileHandle, to root: URL) throws {
        try input.seek(toOffset: UInt64(block.offset))
        var left = block.length
        func read(_ count: Int) throws -> Data? {
            guard left > 0 else { return nil }
            let data = try input.read(upToCount: min(count, left))
            left -= data?.count ?? 0
            return data
        }
        let filter = block.codec == "raw" ? nil : try InputFilter(.decompress,
            using: block.codec == "xz" ? .lzma : .zlib, readingFrom: read)
        var position = 0
        var previous: Index.Entry?
        for file in block.files {
            try Task.checkCancellation()
            let dest = root.appendingPathComponent(file.path)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let prev = previous, prev.start == file.start && prev.sha == file.sha {
                try fm.copyItem(at: root.appendingPathComponent(prev.path), to: dest)
                continue
            }
            guard position <= file.start else { throw Failure("Overlapping HL2Quest index.") }
            var hash = SHA256()
            guard fm.createFile(atPath: dest.path, contents: nil) else { throw Failure("Cannot create VR resource.") }
            let output = try FileHandle(forWritingTo: dest)
            defer { try? output.close() }
            while position < file.start + file.size {
                let skip = position < file.start
                let count = min(1 << 20, (skip ? file.start : file.start + file.size) - position)
                let chunk: Data?
                if let filter { chunk = try filter.readData(ofLength: count) }
                else { chunk = try read(count) }
                guard let chunk, !chunk.isEmpty else { throw Failure("Truncated HL2Quest resource.") }
                position += chunk.count
                if !skip {
                    hash.update(data: chunk)
                    try output.write(contentsOf: chunk)
                }
            }
            guard Data(hash.finalize()).hex == file.sha else { throw Failure("Verification failed: " + file.path) }
            previous = file
        }
    }
}
