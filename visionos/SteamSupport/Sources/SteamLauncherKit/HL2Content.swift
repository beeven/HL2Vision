import Foundation

// One content tree. Ep2 mounts Episode One assets, and all three mount hl2.
public enum HL2Content {
    public struct Part {
        public let folder: String
        public let app: UInt32
        let depots: [UInt32]
        let markers: [String]
    }
    public static let parts = [
        Part(folder: "hl2", app: 220, depots: [221],
             markers: ["hl2_misc_dir.vpk", "hl2_textures_dir.vpk", "maps/d1_trainstation_01.bsp"]),
        Part(folder: "episodic", app: 380, depots: [389, 380],
             markers: ["ep1_pak_dir.vpk", "maps/ep1_citadel_00.bsp"]),
        Part(folder: "ep2", app: 420, depots: [420],
             markers: ["ep2_pak_dir.vpk", "maps/ep2_outland_01.bsp"])
    ]

    static func receipt(_ part: Part, in root: URL) -> URL {
        root.appendingPathComponent(".klepton-\(part.folder).json")
    }

    static func valid(_ path: String, for part: Part) -> Bool {
        let pieces = path.components(separatedBy: "/")
        guard pieces.count > 1, let folder = pieces.first,
              folder == part.folder || (part.app == 220 && folder == "platform"),
              !path.contains("\\"), !path.contains("\0"),
              !pieces.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." }) else { return false }
        return !["bin", "save", "custom"].contains(pieces[1].lowercased()) &&
            !["dll", "so", "exe", "dylib"].contains((path as NSString).pathExtension.lowercased())
    }

    // Source regenerates these sound indexes on first play. Older receipts
    // include their original depot sizes, so ignore them on read as well.
    // Menu backgrounds are complete VR scenes that cannot run on the stock
    // map with only the entity lump applied, so their sizes change after
    // provisioning.
    static func backgroundMap(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return path.contains("/maps/") && name.contains("background") && name.hasSuffix(".bsp")
    }

    static func immutable(_ path: String) -> Bool {
        !path.contains("/cfg/") && !path.hasSuffix("chapterbackgrounds.txt") &&
            !path.lowercased().hasSuffix(".vpk.sound.cache") &&
            !backgroundMap(path) && (path as NSString).lastPathComponent != "gameinfo.txt"
    }

    static func complete(_ part: Part, at root: URL) -> Bool {
        let fm = FileManager.default
        let index = receipt(part, in: root)
        if fm.fileExists(atPath: index.path) {
            // A Steam install is verified once, when the download commits. The
            // VR overlay and the game itself change file sizes afterwards, so
            // re-checking sizes here would turn a working install into
            // "Missing files". Later scans trust the completed receipt.
            guard let data = try? Data(contentsOf: index),
                  let files = try? JSONDecoder().decode([String: UInt64].self, from: data),
                  !files.isEmpty else { return false }
            // A missing or empty directory VPK cannot be supplied by the
            // overlay. Do not compare mutable map, config or cache sizes.
            return files.keys.allSatisfy { path in
                guard valid(path, for: part) else { return false }
                guard path.hasSuffix("_dir.vpk"), part.markers.contains(String(path.dropFirst(part.folder.count + 1))) else { return true }
                let url = root.appendingPathComponent(path)
                return ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
            }
        }
        // Legacy manually staged installs have no Steam manifest.
        func size(_ path: String) -> UInt64? {
            let url = root.appendingPathComponent(path)
            return (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value
        }
        return (part.markers + ["gameinfo.txt"]).allSatisfy { (size(part.folder + "/" + $0) ?? 0) > 0 }
    }

    public static func scan(_ root: URL) -> Set<String> {
        Set(parts.filter { complete($0, at: root) }.map(\.folder))
    }

    // The engine resolves a map from the game dir before custom/*, while the
    // campaign's external entity lump still applies. A stock background with
    // the VR entity lump cannot spawn (its models are not precached), so put
    // the VR backgrounds beside the Steam copies and keep the receipt in step.
    static func overlayBackgrounds(_ source: URL, part: Part, root: URL) throws {
        let fm = FileManager.default
        let maps = source.appendingPathComponent("maps")
        let names = ((try? fm.contentsOfDirectory(atPath: maps.path)) ?? [])
            .filter { $0.contains("background") && $0.hasSuffix(".bsp") }
        guard !names.isEmpty else { return }
        // Episodes resolve their background maps from hl2/maps as well.
        var directories = [root.appendingPathComponent(part.folder + "/maps")]
        if part.folder != "hl2" { directories.append(root.appendingPathComponent("hl2/maps")) }
        for name in names {
            let src = maps.appendingPathComponent(name)
            guard let size = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.uint64Value else { continue }
            for dir in directories {
                let dst = dir.appendingPathComponent(name)
                let current = (try? fm.attributesOfItem(atPath: dst.path)[.size] as? NSNumber)?.uint64Value
                guard current != size else { continue }
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let temp = dir.appendingPathComponent(".campaign-map-" + UUID().uuidString)
                try fm.copyItem(at: src, to: temp)
                if fm.fileExists(atPath: dst.path) {
                    _ = try fm.replaceItemAt(dst, withItemAt: temp, options: .usingNewMetadataOnly)
                } else {
                    try fm.moveItem(at: temp, to: dst)
                }
            }
        }
    }

    // Mount the verified APK overlay via Source's existing custom/*
    // search path. Never touch Steam files, saves or unrelated custom mods.
    public static func provision(_ installed: Set<String>, root: URL, campaigns: URL) throws {
        let fm = FileManager.default
        for part in parts where installed.contains(part.folder) {
            let source = campaigns.appendingPathComponent(part.folder)
            try overlayBackgrounds(source, part: part, root: root)
            let version = try Data(contentsOf: source.appendingPathComponent("version"))
            let custom = root.appendingPathComponent(part.folder + "/custom")
            guard custom.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else {
                throw Failure("Invalid campaign destination.")
            }
            let dest = custom.appendingPathComponent("hl2quest_pcvr_campaign")
            let marker = dest.appendingPathComponent("version")
            let scene = dest.appendingPathComponent("scenes/scenes.image")
            if (try? Data(contentsOf: marker)) == version, fm.fileExists(atPath: scene.path),
               fm.fileExists(atPath: dest.appendingPathComponent("maps").path) { continue }
            try fm.createDirectory(at: custom, withIntermediateDirectories: true)
            let temp = custom.appendingPathComponent(".campaign-" + UUID().uuidString)
            defer { try? fm.removeItem(at: temp) }
            try fm.copyItem(at: source, to: temp)
            if fm.fileExists(atPath: dest.path) {
                // Retain any pre-existing, manually supplied campaign outside custom/*.
                let backup = root.appendingPathComponent(".campaign-backup-\(part.folder)")
                if !fm.fileExists(atPath: marker.path), !fm.fileExists(atPath: backup.path) {
                    try fm.moveItem(at: dest, to: backup)
                    do { try fm.moveItem(at: temp, to: dest) }
                    catch { try? fm.moveItem(at: backup, to: dest); throw error }
                } else {
                    _ = try fm.replaceItemAt(dest, withItemAt: temp, options: .usingNewMetadataOnly)
                }
            } else {
                try fm.moveItem(at: temp, to: dest)
            }
        }
    }

    // The Android launcher merges the APK's VR overlay and resource bundles
    // (models, materials, fonts, menus, weapons, Episode One extras) into
    // srceng on first play. The staged tree mirrors those destinations: copy
    // what is missing or different, then mount the compatibility and weapon
    // bundles from every installed game's gameinfo.
    public static func provisionExtras(root: URL, extras: URL) throws {
        let fm = FileManager.default
        guard let version = try? String(contentsOf: extras.appendingPathComponent("version"), encoding: .utf8),
              !version.isEmpty else { return }
        let marker = root.appendingPathComponent(".klepton-extras")
        let recorded = (try? String(contentsOf: marker, encoding: .utf8)) ?? ""
        let mounts = ((try? String(contentsOf: extras.appendingPathComponent("mounts.txt"), encoding: .utf8)) ?? "")
            .split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
        // The marker only says which extras were merged once. A Steam repair
        // can overwrite an overlay file without touching the marker, and an
        // interrupted copy can leave a short file behind, so verify the whole
        // tree before trusting it; any mismatch merges the extras again.
        let upToDate = recorded == version && extrasInstalled(root: root, extras: extras)
        if !upToDate {
            try copyExtrasTree(root: root, extras: extras)
            guard extrasInstalled(root: root, extras: extras) else {
                throw Failure("HL2Quest resources are incomplete after copying. Check free space.")
            }
        }
        // Run on every scan: the episodes are downloaded later and must get
        // the same mounts once their gameinfo exists.
        for part in parts {
            let info = root.appendingPathComponent(part.folder + "/gameinfo.txt")
            if fm.fileExists(atPath: info.path) { try ensureMounts(gameinfo: info, mounts: mounts) }
        }
        try ensureAnniversaryArgs(root: root)
        if recorded != version { try Data(version.utf8).write(to: marker, options: .atomic) }
        writeProvisionState(root: root, version: version, mounts: mounts)
    }

    // The marker records which extras were merged, not whether they survived a
    // later repair. Compare every staged file with its destination; a missing
    // or truncated file forces the merge again. Files under cfg/ are exempt
    // once present because the player's edits win.
    static func extrasInstalled(root: URL, extras: URL) -> Bool {
        let fm = FileManager.default
        let tree = extras.appendingPathComponent("tree")
        guard let walker = fm.enumerator(at: tree, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return false
        }
        // Enumerators return /private/var/... even when the base URL is
        // /var/..., so compare canonical paths on both sides.
        let resolvedTree = tree.resolvingSymlinksInPath().path
        let prefix = resolvedTree.hasSuffix("/") ? resolvedTree : resolvedTree + "/"
        var count = 0
        for case let source as URL in walker {
            guard (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  source.resolvingSymlinksInPath().path.hasPrefix(prefix) else { continue }
            let relative = String(source.resolvingSymlinksInPath().path.dropFirst(prefix.count))
            guard !relative.isEmpty, !relative.contains("\\"), !relative.contains("\0"),
                  !relative.split(separator: "/").contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
                return false
            }
            let destination = root.appendingPathComponent(relative)
            if relative.contains("/cfg/"), fm.fileExists(atPath: destination.path) { count += 1; continue }
            let wanted = UInt64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            let current = (try? fm.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.uint64Value
            guard current == wanted else { return false }
            count += 1
        }
        return count > 0
    }

    static func copyExtrasTree(root: URL, extras: URL) throws {
        let fm = FileManager.default
        let tree = extras.appendingPathComponent("tree")
        guard let walker = fm.enumerator(at: tree, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
            throw Failure("Missing HL2Quest resources.")
        }
        // Enumerators return /private/var/... even when the base URL is
        // /var/... (Application Support), so a raw prefix test silently
        // skipped every file. Compare canonical paths instead.
        let resolvedTree = tree.resolvingSymlinksInPath().path
        let prefix = resolvedTree.hasSuffix("/") ? resolvedTree : resolvedTree + "/"
        let base = root.resolvingSymlinksInPath().path
        for case let source as URL in walker {
            guard (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  source.resolvingSymlinksInPath().path.hasPrefix(prefix) else { continue }
            let relative = String(source.resolvingSymlinksInPath().path.dropFirst(prefix.count))
            guard !relative.isEmpty, !relative.contains("\\"), !relative.contains("\0"),
                  !relative.split(separator: "/").contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
                throw Failure("Invalid HL2Quest resource path.")
            }
            let destination = root.appendingPathComponent(relative)
            guard destination.resolvingSymlinksInPath().path.hasPrefix(base + "/") else {
                throw Failure("Invalid HL2Quest resource destination.")
            }
            // Keep a config the player already edited once it exists.
            if relative.contains("/cfg/"), fm.fileExists(atPath: destination.path) { continue }
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let temp = destination.deletingLastPathComponent().appendingPathComponent(".hl2quest-" + UUID().uuidString)
            try fm.copyItem(at: source, to: temp)
            if rename(temp.path, destination.path) != 0 {
                try? fm.removeItem(at: temp)
                throw Failure("Could not install \(relative). Check free space.")
            }
        }
    }

    // Same shape as Android's UserModGameInfo block: the compatibility bundle
    // and the versioned modern-weapons bundle are plain Game mounts.
    static func ensureMounts(gameinfo: URL, mounts: [String]) throws {
        guard !mounts.isEmpty else { return }
        let data: Data
        do { data = try Data(contentsOf: gameinfo) }
        catch { throw Failure("Could not read \(gameinfo.lastPathComponent): \(error.localizedDescription)") }
        guard let raw = String(data: data, encoding: .utf8) else {
            throw Failure("\(gameinfo.lastPathComponent) is not valid UTF-8.")
        }
        // Swift treats CRLF as one Character, so search and edit a LF copy,
        // then restore the file's original line ending.
        let crlf = raw.contains("\r\n")
        var text = crlf ? raw.replacingOccurrences(of: "\r\n", with: "\n") : raw
        let begin = "// HL2Q3VR USER MODS BEGIN"
        let end = "// HL2Q3VR USER MODS END"
        if let from = text.range(of: begin), let to = text.range(of: end, range: from.upperBound..<text.endIndex) {
            let start = text[..<from.lowerBound].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
            var finish = to.upperBound
            if let nl = text[finish...].firstIndex(of: "\n") { finish = text.index(after: nl) }
            text.removeSubrange(start..<finish)
        }
        guard let search = text.range(of: "SearchPaths"),
              let brace = text[search.upperBound...].firstIndex(of: "{"),
              let nl = text[brace...].firstIndex(of: "\n") else {
            throw Failure("\(gameinfo.lastPathComponent) has no SearchPaths block.")
        }
        let lines = [begin] + mounts.map { "\t\t\tGame\t\"\($0)\"" } + [end]
        text.insert(contentsOf: lines.joined(separator: "\n") + "\n", at: text.index(after: nl))
        let output = crlf ? text.replacingOccurrences(of: "\n", with: "\r\n") : text
        if output == raw { return }
        try Data(output.utf8).write(to: gameinfo, options: .atomic)
    }

    // The Android launcher passes these for the stock campaigns; this port
    // hands them to the engine through klepton-env.txt instead. Merge into an
    // existing KL_SDL2_ARGS line: a stale line without these flags must not
    // stop the compatibility shaders from loading.
    static let anniversaryFlags: [(flag: String, value: String)] = [
        ("+hl2_anniversary_resources", "1"),
        ("+mat_anniversary_visuals", "1"),
        ("+mat_anniversary_bicubic", "1"),
    ]

    static func ensureAnniversaryArgs(root: URL) throws {
        let env = root.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("klepton-env.txt")
        let current = (try? String(contentsOf: env, encoding: .utf8)) ?? ""
        let prefix = "KL_SDL2_ARGS="
        var lines: [String] = current.isEmpty
            ? [] : current.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        var value = ""
        if let at = lines.firstIndex(where: { $0.hasPrefix(prefix) }) {
            value = String(lines[at].dropFirst(prefix.count))
        }
        var tokens = value.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        for item in anniversaryFlags {
            while let at = tokens.firstIndex(of: item.flag) {
                tokens.remove(at: at)
                if at < tokens.count, tokens[at] == "0" || tokens[at] == "1" { tokens.remove(at: at) }
            }
        }
        for item in anniversaryFlags { tokens.append(item.flag); tokens.append(item.value) }
        let line = prefix + tokens.joined(separator: " ")
        if let at = lines.firstIndex(where: { $0.hasPrefix(prefix) }) { lines[at] = line } else { lines.append(line) }
        let output = lines.joined(separator: "\n") + "\n"
        if output != current { try Data(output.utf8).write(to: env, options: .atomic) }
    }

    // A small breadcrumb beside the other receipts: if a launch ever comes up
    // with the old missing-texture look, this says what provisioning last saw.
    static func writeProvisionState(root: URL, version: String, mounts: [String]) {
        let env = root.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("klepton-env.txt")
        let envLine = ((try? String(contentsOf: env, encoding: .utf8)) ?? "")
            .split(whereSeparator: \.isNewline)
            .first { $0.hasPrefix("KL_SDL2_ARGS=") }.map(String.init) ?? ""
        let infoText = (try? String(contentsOf: root.appendingPathComponent("hl2/gameinfo.txt"), encoding: .utf8)) ?? ""
        let patched = infoText.contains("HL2Q3VR USER MODS BEGIN") &&
            mounts.allSatisfy { infoText.contains("Game\t\"\($0)\"") }
        let state = [
            "version=\(version)",
            "gameinfo=\(patched ? "mounted" : "not-mounted")",
            "mounts=\(mounts.count)",
            "anniversary=\(envLine.contains("+hl2_anniversary_resources 1") && envLine.contains("+mat_anniversary_visuals 1") && envLine.contains("+mat_anniversary_bicubic 1") ? "on" : "off")",
            "env=\(envLine)",
        ].joined(separator: "\n") + "\n"
        try? Data(state.utf8).write(to: root.appendingPathComponent(".klepton-provision-state"), options: .atomic)
    }

    // One provisioning pass for callers that only have the root, notably the
    // launch path: a launch must never run on a half-provisioned tree even if
    // the last scan was superseded.
    public static func provisionAll(root: URL, campaigns: URL, extras: URL) throws {
        let found = scan(root)
        guard !found.isEmpty else { return }
        try provision(found, root: root, campaigns: campaigns)
        if found.contains("hl2") { try provisionExtras(root: root, extras: extras) }
    }

    public static func required(_ game: String) -> [Part] {
        guard let index = parts.firstIndex(where: { $0.folder == game }) else { return [] }
        return Array(parts.prefix(through: index))
    }

    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    // Steam treats cell_id as a preference and may return only neighbouring cells.
    static func eligible(_ servers: [ContentServer], app: UInt32, selected: UInt32?) -> [ContentServer] {
        servers.filter {
            (selected == nil || $0.cellID == selected) && !$0.chinaOnly &&
            $0.https != "unavailable" && ($0.allowedAppIDs.isEmpty || $0.allowedAppIDs.contains(app))
        }
    }

    // Keep disk I/O, manifest processing and verification off the main actor.
    public static func install(_ parts: [Part], root: URL, cm: CMClient, cell: SteamCell?,
                        onHost: @escaping @Sendable (String) -> Void,
                        progress: @escaping @Sendable (Double, Double, String) -> Void) async throws {
        let fm = FileManager.default
        let apps = SteamApps(cm: cm)
        let automatic = await cm.cellID
        let servers = try await apps.contentServers(cellID: cell?.id ?? automatic, maxServers: cell == nil ? 20 : 100)
        guard !servers.isEmpty else { throw Failure("No CDN available. Try Automatic.") }
        let stage = root.deletingLastPathComponent().appendingPathComponent(".klepton-downloads")
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        struct Job {
            let part: Part
            let downloader: DepotDownloader
            let files: [DepotManifest.File]
            let directory: URL
        }
        var jobs: [Job] = []
        for part in parts {
            let eligible = eligible(servers, app: part.app, selected: cell?.id)
            if eligible.isEmpty, let cell {
                throw Failure("Steam returned no usable HTTPS server for \(cell.name) (cell \(cell.id)). Choose another region or Automatic.")
            }
            guard !eligible.isEmpty else { throw Failure("No eligible CDN. Try Automatic.") }
            let cdn = CDNClient(servers: eligible, strict: cell != nil, onHost: onHost)
            let info = try await apps.appInfo(part.app)
            for id in part.depots {
                try Task.checkCancellation()
                guard let gid = info.depots.first(where: { $0.id == id })?.publicManifest else {
                    throw Failure("Steam did not return a public manifest for depot \(id).")
                }
                let key = try await apps.depotKey(depotID: id, appID: part.app)
                let code = try await apps.manifestRequestCode(appID: part.app, depotID: id, manifestID: gid)
                let manifest = try await cdn.manifest(depotID: id, manifestID: gid, requestCode: code, depotKey: key)
                guard manifest.depotID == id, manifest.manifestID == gid,
                      !manifest.files.contains(where: \.isSymlink) else { throw Failure("Unexpected Steam manifest.") }
                let dir = stage.appendingPathComponent("\(id)-\(gid)")
                let dl = DepotDownloader(cdn: cdn, depotID: id, key: key, manifest: manifest, root: dir)
                dl.localPath = { valid($0, for: part) ? $0 : nil }
                let files = manifest.files.filter { !$0.isDirectory && valid($0.name, for: part) }
                guard !files.isEmpty else { throw Failure("Missing content for \(part.folder).") }
                jobs.append(Job(part: part, downloader: dl, files: files, directory: dir))
            }
        }
        let total = Double(jobs.reduce(UInt64(0)) { $0 + $1.downloader.plannedBytes })
        guard total > 0 else { throw Failure("Empty download.") }
        let fetcher = BackgroundChunkFetcher.shared
        let batches = jobs.map { job in
            SteamBatch(servers: job.downloader.cdn.baseURLs,
                       chunks: job.downloader.remaining(staged: fetcher.staged).reversed())
        }
        try await fetcher.start(batches, onHost: onHost)
        progress(0, 0, "Downloading")
        var done: UInt64 = 0
        for job in jobs {
            try await fetcher.waitForForeground()
            let start = done
            job.downloader.backgroundFetcher = fetcher
            try await job.downloader.run(staged: fetcher.staged) { p in
                progress(Double(start + p.doneBytes) / total, p.bytesPerSecond / 1_000_000,
                         p.bytesPerSecond > 0 ? "Downloading" : "Downloading / unpacking")
            }
            try await fetcher.waitForForeground()
            done += job.downloader.plannedBytes
            progress(Double(done) / total, 0, "Verifying")
            guard try job.downloader.verify().isEmpty else {
                try fm.removeItem(at: job.directory)
                throw Failure("Verification failed. Retry to fetch the damaged depot.")
            }
        }
        try await fetcher.waitForForeground()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for part in parts {
            let index = receipt(part, in: root)
            var sizes = [String: UInt64]()
            let selected = jobs.filter { $0.part.app == part.app }
            // An interrupted commit must never fall back to the legacy marker check.
            try Data("{}".utf8).write(to: index, options: .atomic)
            for job in selected {
                for file in job.files {
                    let destination = root.appendingPathComponent(file.name)
                    // Keep existing local config and controller bindings on repair.
                    if file.name.contains("/cfg/"), fm.fileExists(atPath: destination.path) { continue }
                    let parent = destination.deletingLastPathComponent()
                    guard parent.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else {
                        throw Failure("Invalid game directory.")
                    }
                    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                    let source = job.directory.appendingPathComponent(file.name)
                    // Copy-on-write on APFS. Preserve staged chunks until the entire part commits.
                    let temporary = parent.appendingPathComponent(UUID().uuidString)
                    try fm.copyItem(at: source, to: temporary)
                    if rename(temporary.path, destination.path) != 0 {
                        try? fm.removeItem(at: temporary)
                        throw Failure("Could not install \(file.name). Check free space.")
                    }
                    if immutable(file.name) {
                        sizes[file.name] = file.size
                    }
                }
            }
            if part.app == 220 {
                let table = root.appendingPathComponent("hl2/scripts/chapterbackgrounds.txt")
                if fm.fileExists(atPath: table.path) {
                    try Data(contentsOf: table).write(to: table.deletingLastPathComponent()
                        .appendingPathComponent("chapterbackgrounds.hl2.txt"), options: .atomic)
                }
            }
            try JSONEncoder().encode(sizes).write(to: index, options: .atomic)
            // Downloads replace some overlaid files; force the next scan to
            // merge the extras again (unchanged files are skipped by size).
            try? fm.removeItem(at: root.appendingPathComponent(".klepton-extras"))
            for job in selected { try? fm.removeItem(at: job.directory) }
        }
    }
}

