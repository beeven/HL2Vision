import Foundation

// Adapted from Glovebox's BackgroundChunkFetcher. Queue each depot against its
// own permitted CDN list. No Steam account, token or depot key is serialized.
struct SteamBatch: Codable, Sendable {
    let servers: [URL]
    var chunks: [ChunkRequest]
}

struct SteamQueue: Codable, Sendable {
    let id: UUID
    var batches: [SteamBatch]

    // Remove work only after it has a system task. On relaunch a plan rebuilt
    // from the journal also recovers any interrupted task submissions.
    mutating func take(_ count: Int, excluding: Set<String>) -> [(URL, ChunkRequest)] {
        var result: [(URL, ChunkRequest)] = []
        while result.count < count && !batches.isEmpty {
            let index = batches.count - 1
            guard let chunk = batches[index].chunks.popLast() else {
                batches.removeLast()
                continue
            }
            let hosts = batches[index].servers
            guard !excluding.contains(chunk.name), !hosts.isEmpty else { continue }
            let base = hosts[result.count % min(4, hosts.count)]
            guard let url = URL(string: chunk.path, relativeTo: base)?.absoluteURL,
                  url.scheme == "https", url.host == base.host,
                  !chunk.name.contains("/"), !chunk.name.contains("..") else { continue }
            result.append((url, chunk))
        }
        return result
    }
}

public final class BackgroundChunkFetcher: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    public static let shared = BackgroundChunkFetcher(
        root: URL.applicationSupportDirectory.appendingPathComponent("HL2Transfers", isDirectory: true),
        sessionID: identifier)
    public static let identifier = "klepton.hl2.steam.chunks.v1"
    private let worker = DispatchQueue(label: "klepton.steam.background")
    private let file: URL
    let staged: StagedChunks
    private var plan: SteamQueue?
    private var outstanding = Set<String>()
    private var completions: [() -> Void] = []
    private var received: UInt64 = 0
    private let sessionID: String
    private var lastHost = ""
    private var lastReport = Date.distantPast
    private var report: (@Sendable (String) -> Void)?
    private var reconnecting = false
    private var eventsDelivered = false
    private var connected = false
    private var background = false
    private var revision = 0

    init(root: URL, sessionID: String) {
        self.sessionID = sessionID
        staged = StagedChunks(installRoot: root)
        file = root.appendingPathComponent("queue.json")
        plan = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(SteamQueue.self, from: $0) }
        super.init()
    }

    // Accessed only on worker. Delegate callbacks are serialized on the same queue.
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: sessionID)
        cfg.sessionSendsLaunchEvents = true
        cfg.isDiscretionary = false
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegateQueue = OperationQueue()
        delegateQueue.maxConcurrentOperationCount = 1
        delegateQueue.underlyingQueue = worker
        return URLSession(configuration: cfg, delegate: self, delegateQueue: delegateQueue)
    }()

    public func handleEvents(_ completion: @escaping () -> Void) {
        worker.async {
            self.completions.append(completion)
            self.connect()
        }
    }

    public func activate() { worker.async { self.connect() } }

    private func connect() {
        guard !connected else { return }
        connected = true
        reconnecting = true
        let ticket = revision
        session.getAllTasks { tasks in
            self.worker.async {
                self.reconnecting = false
                if self.revision == ticket { self.reconcile(tasks) }
                self.finishIfReady()
            }
        }
    }

    private func reconcile(_ tasks: [URLSessionTask]) {
        if plan != nil {
            do { try FileManager.default.createDirectory(at: staged.folder, withIntermediateDirectories: true) }
            catch { NSLog("[HL2 BG] cannot restore staging folder: %@", error.localizedDescription) }
        }
        outstanding.removeAll()
        for task in tasks {
            guard let id = plan?.id, let tag = task.taskDescription,
                  tag.hasPrefix(id.uuidString + ":"), task.state != .canceling && task.state != .completed else {
                task.cancel()
                continue
            }
            outstanding.insert(tag)
            if task.state == .suspended { task.resume() }
        }
        refill()
    }

    public func setBackground(_ away: Bool) {
        worker.async { self.background = away }
    }

    func waitForForeground() async throws {
        while worker.sync(execute: { background }) {
            try await Task.sleep(for: .milliseconds(300))
        }
        try Task.checkCancellation()
    }

    // Foreground entry replaces a stale system plan only after fetching fresh
    // manifests. Keep any chunks that finished during authentication.
    func start(_ batches: [SteamBatch], onHost: @escaping @Sendable (String) -> Void) async throws {
        let tasks = await sessionTasks()
        try Task.checkCancellation()
        try worker.sync {
            let fm = FileManager.default
            try fm.createDirectory(at: staged.folder, withIntermediateDirectories: true)
            var root = file.deletingLastPathComponent()
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
            let fresh = SteamQueue(id: UUID(), batches: batches.reversed())
            try JSONEncoder().encode(fresh).write(to: file, options: .atomic)
            revision += 1
            connected = true
            tasks.forEach { $0.cancel() }
            outstanding.removeAll()
            received = 0
            report = onHost
            lastHost = ""
            plan = fresh
            refill()
        }
    }

    private func sessionTasks() async -> [URLSessionTask] {
        await withCheckedContinuation { continuation in
            worker.async { self.session.getAllTasks { continuation.resume(returning: $0) } }
        }
    }

    public func stop(clearStaged: Bool = false) async {
        worker.sync {
            revision += 1
            report = nil
            plan = nil
            outstanding.removeAll()
            try? FileManager.default.removeItem(at: file)
            if clearStaged { staged.clear() }
        }
        let tasks = await sessionTasks()
        worker.sync {
            for task in tasks {
                if let id = plan?.id, task.taskDescription?.hasPrefix(id.uuidString + ":") == true { continue }
                task.cancel()
            }
        }
    }

    private func refill() {
        guard outstanding.isEmpty, plan != nil else { return }
        let items = plan!.take(768, excluding: staged.names())
        for (url, chunk) in items {
            let task = session.downloadTask(with: url)
            let tag = plan!.id.uuidString + ":" + chunk.name
            task.taskDescription = tag
            outstanding.insert(tag)
            task.countOfBytesClientExpectsToSend = 300
            task.countOfBytesClientExpectsToReceive = Int64(chunk.bytes) + 1024
            task.resume()
        }
        // Retain the generation even when all remaining work is in flight.
        do { try JSONEncoder().encode(plan).write(to: file, options: .atomic) }
        catch { NSLog("[HL2 BG] queue checkpoint failed: %@", error.localizedDescription) }
        NSLog("[HL2 BG] scheduled %d chunks", items.count)
    }

    func snapshot() -> (busy: Bool, bytes: UInt64) {
        worker.sync { (!outstanding.isEmpty, received) }
    }

    public func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                           didFinishDownloadingTo location: URL) {
        // On a cold system wake, delivery can precede getAllTasks.
        guard let id = plan?.id, let tag = task.taskDescription, tag.hasPrefix(id.uuidString + ":"),
              let name = tag.split(separator: ":").last.map(String.init),
              !name.contains("/"), !name.contains(".."),
              let response = task.response as? HTTPURLResponse, response.statusCode == 200,
              let actual = response.url?.host, actual == task.originalRequest?.url?.host,
              response.url?.scheme == "https" else { return }
        let destination = staged.url(name)
        do {
            if FileManager.default.fileExists(atPath: destination.path) { return }
            try FileManager.default.moveItem(at: location, to: destination)
            received += UInt64(max(0, task.countOfBytesReceived))
            if lastHost != actual && (lastHost.isEmpty || Date().timeIntervalSince(lastReport) >= 1) {
                lastReport = Date()
                lastHost = actual
                report?(actual)
            }
        } catch { NSLog("[HL2 BG] staging failed: %@", error.localizedDescription) }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let tag = task.taskDescription, outstanding.remove(tag) != nil else { return }
        if outstanding.isEmpty { refill() }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        eventsDelivered = true
        finishIfReady()
    }

    private func finishIfReady() {
        guard eventsDelivered, !reconnecting else { return }
        eventsDelivered = false
        let callbacks = completions
        completions.removeAll()
        DispatchQueue.main.async { callbacks.forEach { $0() } }
    }
}
