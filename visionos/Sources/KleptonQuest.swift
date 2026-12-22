import SwiftUI
import SteamLauncherKit
import UniformTypeIdentifiers

/// Separate from Steam so that a Steam pause or sign-out cannot cancel the
/// shared VR payload. All session delegates use the main operation queue.
@MainActor
final class QuestTransfer: NSObject, ObservableObject, @preconcurrency URLSessionDownloadDelegate {
    static let shared = QuestTransfer()
    static let identifier = "klepton.hl2.quest.1.03.5"
    @Published private(set) var installed = QuestResources.ready()
    @Published private(set) var status = ""
    @Published private(set) var fraction = 0.0
    @Published private(set) var speed = 0.0
    @Published var error = ""
    private var foreground = false
    private var attached = false
    private var downloading: URLSessionDownloadTask?
    private var completion: (() -> Void)?
    private var sample = (Date(), Int64(0))
    private var pending: Bool {
        get { UserDefaults.standard.bool(forKey: Self.identifier) }
        set { UserDefaults.standard.set(newValue, forKey: Self.identifier) }
    }
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    func wake(_ callback: @escaping () -> Void) {
        completion = callback
        _ = session
    }

    func sceneChanged(_ active: Bool) {
        foreground = active
        guard active else { return }
        if installed {
            if pending {
                try? FileManager.default.removeItem(at: QuestResources.apk)
                pending = false
            }
            return
        }
        if !attached {
            attached = true
            if pending && !hasAPK { start() }
        }
        unpackIfPossible()
    }

    private var hasAPK: Bool { FileManager.default.fileExists(atPath: QuestResources.apk.path) }

    func start() {
        guard !installed, status.isEmpty else { return }
        error = ""
        if hasAPK { unpackIfPossible(); return }
        do { try QuestResources.prepareDirectory() }
        catch { self.error = error.localizedDescription; return }
        pending = true
        status = "Downloading"
        fraction = 0
        speed = 0
        Task {
            let tasks = await session.allTasks
            guard status == "Downloading", pending else { return }
            if hasAPK { status = ""; unpackIfPossible(); return }
            let task = tasks.compactMap { $0 as? URLSessionDownloadTask }.first {
                $0.state == .running || $0.state == .suspended
            } ?? session.downloadTask(with: QuestResources.url)
            downloading = task
            sample = (Date(), task.countOfBytesReceived)
            fraction = Double(task.countOfBytesReceived) / Double(QuestResources.bytes)
            task.resume()
        }
    }

    func cancel() {
        guard status == "Downloading" else { return }
        let task = downloading
        pending = false
        downloading = nil
        task?.cancel()
        status = ""
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard downloadTask == downloading else { return }
        let elapsed = Date().timeIntervalSince(sample.0)
        guard elapsed >= 0.4 else { return }
        speed = max(0, Double(totalBytesWritten - sample.1) / elapsed / 1e6)
        sample = (Date(), totalBytesWritten)
        fraction = min(1, Double(totalBytesWritten) / Double(QuestResources.bytes))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard pending, !installed, downloading == nil || downloading == downloadTask else { return }
        downloading = nil
        speed = 0
        status = ""
        do {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200,
                  downloadTask.response?.url?.scheme == "https",
                  try location.resourceValues(forKeys: [.fileSizeKey]).fileSize == QuestResources.bytes else {
                throw URLError(.badServerResponse)
            }
            try QuestResources.prepareDirectory()
            try FileManager.default.moveItem(at: location, to: QuestResources.apk)
            unpackIfPossible()
        } catch {
            pending = false
            self.error = error.localizedDescription
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError failure: Error?) {
        guard let failure, pending, downloading == task || (downloading == nil && status.isEmpty && !hasAPK),
              (failure as? URLError)?.code != .cancelled else { return }
        downloading = nil
        status = ""
        pending = false
        error = failure.localizedDescription
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let callback = completion
        completion = nil
        callback?()
    }

    func importAPK(_ source: URL) {
        guard status.isEmpty, !installed else { return }
        status = "Importing"
        error = ""
        fraction = 0
        speed = 0
        Task {
            do {
                try await Task.detached {
                    let scoped = source.startAccessingSecurityScopedResource()
                    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                    try QuestResources.prepareDirectory()
                    guard try source.resourceValues(forKeys: [.fileSizeKey]).fileSize == QuestResources.bytes else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let temp = QuestResources.directory.appendingPathComponent("import.tmp")
                    try? FileManager.default.removeItem(at: temp)
                    defer { try? FileManager.default.removeItem(at: temp) }
                    try FileManager.default.copyItem(at: source, to: temp)
                    try FileManager.default.moveItem(at: temp, to: QuestResources.apk)
                }.value
                pending = true
                status = ""
                unpackIfPossible()
            } catch {
                status = ""
                self.error = "Use HL2VR-Standalone-1.03.5.apk. " + error.localizedDescription
            }
        }
    }

    private func unpackIfPossible() {
        guard foreground, !installed, status.isEmpty, hasAPK, error.isEmpty else { return }
        status = "Verifying APK"
        fraction = 0
        speed = 0
        Task {
            do {
                try await Task.detached {
                    try QuestResources.install(from: QuestResources.apk) { value in
                        Task { @MainActor in
                            let transfer = QuestTransfer.shared
                            guard !transfer.status.isEmpty else { return }
                            transfer.status = "Unpacking & verifying"
                            transfer.fraction = value
                        }
                    }
                }.value
                try? FileManager.default.removeItem(at: QuestResources.apk)
                pending = false
                await HL2Steam.shared.questInstalled()
                installed = true
            } catch {
                pending = false
                try? FileManager.default.removeItem(at: QuestResources.apk)
                self.error = error.localizedDescription
            }
            status = ""
        }
    }
}

struct QuestResourceRow: View {
    @ObservedObject var transfer: QuestTransfer
    @State private var importing = false

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("HL2Quest VR Resources").bold()
                    Spacer()
                    if !transfer.status.isEmpty {
                        Text(transfer.status)
                        Text(transfer.fraction, format: .percent)
                        if transfer.speed > 0 { Text(String(format: "%.1f MB/s", transfer.speed)) }
                    }
                }
                if !transfer.status.isEmpty {
                    ProgressView(value: transfer.fraction).tint(.orange)
                } else if !transfer.error.isEmpty {
                    Text(transfer.error).foregroundStyle(.orange).lineLimit(2)
                } else {
                    Text("1.03.5 · 761 MB · Shared by all three games").foregroundStyle(.secondary)
                }
            }
            if transfer.status.isEmpty {
                Button("Import APK") { importing = true }
                Button(transfer.error.isEmpty ? "Download" : "Retry") { transfer.start() }
                    .buttonStyle(.borderedProminent).tint(.orange)
            } else if transfer.status == "Downloading" {
                Button("Cancel") { transfer.cancel() }
            }
        }
        .font(.callout).monospacedDigit()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): transfer.importAPK(url)
            case .failure(let error): transfer.error = error.localizedDescription
            }
        }
    }
}
