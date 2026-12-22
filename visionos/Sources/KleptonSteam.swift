#if canImport(SteamLauncherKit)
import SwiftUI
import SteamLauncherKit
import UIKit

final class SteamTransferDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        if identifier == QuestTransfer.identifier {
            QuestTransfer.shared.wake(completionHandler)
            return
        }
        guard identifier == BackgroundChunkFetcher.identifier else { completionHandler(); return }
        BackgroundChunkFetcher.shared.handleEvents(completionHandler)
    }
}

extension HL2Content {
    static let root = URL(fileURLWithPath: Paths.container).appendingPathComponent("android-files/srceng")
}

@MainActor
final class HL2Steam: ObservableObject {
    static let shared = HL2Steam()
    @Published private(set) var installed = Set<String>()
    @Published private(set) var owned = Set<String>()
    @Published private(set) var checking = true
    @Published private(set) var campaignError = ""
    @Published private(set) var account = ""
    @Published private(set) var prompt = ""
    @Published private(set) var codeRequired = false
    @Published private(set) var error = ""
    @Published private(set) var active: String?
    @Published private(set) var fraction = 0.0
    @Published private(set) var speed = 0.0
    @Published private(set) var phase = ""
    @Published var cell = UserDefaults.standard.integer(forKey: "hl2.steam.cell") {
        didSet { UserDefaults.standard.set(cell, forKey: "hl2.steam.cell") }
    }
    let cells = (try? SteamCell.load()) ?? []
    var region: String { cells.first { Int($0.id) == cell }?.name ?? "Automatic" }
    @Published private(set) var downloadHost = ""
    @Published private(set) var restoring = false
    private let store = SteamSessionStore(service: "klepton.hl2.steam")
    private var checkedSession = false
    private var cm = CMClient()
    private var auth: SteamAuthSession?
    private var task: Task<Void, Never>?
    private var transfer: Task<Void, Never>?
    private var generation = 0
    private var scanID = 0
    private var source = HL2Content.root
    private static let resumeKey = "klepton.hl2.pendingDownload"
    private var foreground = false
    private var suspendedDuringTransfer = false
    private var preparation: UIBackgroundTaskIdentifier = .invalid

    private func endPreparation() {
        guard preparation != .invalid else { return }
        UIApplication.shared.endBackgroundTask(preparation)
        preparation = .invalid
    }
    private var pendingGame: String? {
        get { UserDefaults.standard.string(forKey: Self.resumeKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.resumeKey) }
    }

    func sceneChanged(_ phase: ScenePhase) {
        foreground = phase == .active
        QuestTransfer.shared.sceneChanged(foreground)
        let fetcher = BackgroundChunkFetcher.shared
        fetcher.setBackground(!foreground)
        if foreground {
            if pendingGame != nil { fetcher.activate() }
            restoreOnce()
            resumeIfReady()
        } else if active != nil {
            suspendedDuringTransfer = true
            speed = 0
        }
    }

    private func resumeIfReady() {
        guard foreground, !checking, active == nil, source == HL2Content.root,
              let game = pendingGame else { return }
        if ready(game) {
            pendingGame = nil
            Task { await BackgroundChunkFetcher.shared.stop(clearStaged: true) }
        } else if canDownload(game) {
            download(game)
        }
    }

    private var needsQuestScan = false

    func questInstalled() async {
        guard source == HL2Content.root else { return }
        // Steam may be committing a depot or scanning it on another executor.
        // Defer any overlay writes until the current operation has finished.
        needsQuestScan = true
        if active == nil && !checking { await scan(source) }
    }

    func scan(_ root: URL) async {
        scanID += 1
        let ticket = scanID
        checking = true
        source = root
        needsQuestScan = false
        let campaigns = QuestResources.resources.appendingPathComponent("HL2Campaigns")
        let extras = QuestResources.resources.appendingPathComponent("HL2Extras")
        let (found, issue) = await Task.detached { () -> (Set<String>, String) in
            let found = HL2Content.scan(root)
            // A separately picked folder is user-managed and may be read-only.
            if root == HL2Content.root && QuestResources.ready() {
                do {
                    try HL2Content.provision(found, root: root, campaigns: campaigns)
                    // The VR overlay and resource bundles ride along with the
                    // base HL2 install; Ep1/Ep2 mount them through hl2.
                    if found.contains("hl2") {
                        try HL2Content.provisionExtras(root: root, extras: extras)
                    }
                }
                catch { return (found, "HL2Quest setup failed: " + error.localizedDescription) }
            }
            return (found, "")
        }.value
        guard ticket == scanID else { return }
        if needsQuestScan {
            await scan(root)
            return
        }
        campaignError = issue
        installed = found
        checking = false
        resumeIfReady()
    }

    func ready(_ game: String) -> Bool {
        !checking && installed.contains(game) && HL2Content.required(game).allSatisfy { installed.contains($0.folder) }
    }

    func canDownload(_ game: String) -> Bool {
        !checking && !ready(game) && owned.contains(game) && active == nil &&
        HL2Content.required(game).allSatisfy { installed.contains($0.folder) || owned.contains($0.folder) }
    }

    func label(_ game: String) -> String {
        if checking { return "Checking…" }
        if active == game { return phase }
        if ready(game) { return "Installed" }
        if account.isEmpty { return "Missing files" }
        if !owned.contains(game) { return "Not owned" }
        if active != nil { return "Missing files" }
        return canDownload(game) ? "Ready to download" : "Missing dependency"
    }

    private func restoreOnce() {
        guard !checkedSession else { return }
        checkedSession = true
        do {
            guard let credentials = try store.load() else { return }
            if let expiry = credentials.expires, expiry <= Date() {
                try store.clear()
                error = "Steam session expired. Sign in again."
                return
            }
            restoring = true
            prompt = "Restoring Steam session…"
            let id = generation
            task = Task { [cm] in
                do {
                    try await cm.connect()
                    try Task.checkCancellation()
                    try await logOn(credentials, cm: cm, save: false)
                } catch {
                    guard generation == id else { return }
                    if SteamSessionStore.invalidatesSession(error) {
                        signOut()
                        if self.error.isEmpty { self.error = "Steam session expired. Sign in again." }
                    } else {
                        failed(error, id: id)
                        if pendingGame != nil { checkedSession = false }
                    }
                }
            }
        } catch {
            checkedSession = false
            self.error = "Could not read the Steam session from Keychain."
        }
    }

    func signOut() {
        guard active == nil else { return }
        pendingGame = nil
        Task { await BackgroundChunkFetcher.shared.stop(clearStaged: true) }
        do { try store.clear() }
        catch { self.error = "Could not remove the Steam session from Keychain. Try signing out again."; return }
        cancelLogin()
    }

    func cancelLogin() {
        checkedSession = true
        restoring = false
        generation += 1
        task?.cancel()
        let old = cm
        cm = CMClient()
        Task { await old.disconnect() }
        auth = nil
        account = ""
        owned = []
        prompt = ""
        error = ""
        codeRequired = false
    }

    func signIn(_ name: String, password: String) {
        cancelLogin()
        let id = generation
        let saved = try? store.load()
        let guardData = saved?.accountName.caseInsensitiveCompare(name) == .orderedSame ? saved?.guardData : nil
        prompt = "Connecting to Steam…"
        task = Task { [cm] in
            do {
                try await cm.connect()
                let session = try await SteamAuth.beginCredentials(cm: cm, accountName: name,
                    password: password, guardData: guardData, deviceName: "Klepton on Apple Vision Pro")
                try Task.checkCancellation()
                auth = session
                if session.needsCode {
                    switch session.prompt {
                    case .deviceCode, .emailCode:
                        codeRequired = true
                        prompt = session.prompt == .deviceCode ? "Enter your Steam Guard code." : "Enter the code Steam sent by email."
                        return
                    default:
                        prompt = "Open Steam Guard on your phone and tap Approve for Klepton on Apple Vision Pro."
                    }
                }
                try await finish(session, cm: cm)
            } catch { failed(error, id: id) }
        }
    }

    func submit(_ code: String) {
        guard let auth, codeRequired else { return }
        let id = generation
        codeRequired = false
        prompt = "Verifying Steam Guard…"
        task = Task { [cm] in
            do {
                try await auth.submit(code: code)
                try Task.checkCancellation()
                try await finish(auth, cm: cm)
            } catch { failed(error, id: id) }
        }
    }

    private func failed(_ reason: Error, id: Int) {
        guard generation == id else { return }
        cancelLogin()
        error = "Steam sign-in failed. \(reason)"
    }

    private func finish(_ session: SteamAuthSession, cm: CMClient) async throws {
        let credentials = try await session.waitForApproval()
        try Task.checkCancellation()
        auth = nil
        try await logOn(credentials, cm: cm, save: true)
    }

    private func logOn(_ credentials: SteamCredentials, cm: CMClient, save: Bool) async throws {
        prompt = "Checking your Steam library…"
        _ = try await cm.logon(accountName: credentials.accountName,
                               refreshToken: credentials.refreshToken, machineName: "Klepton on Apple Vision Pro")
        try Task.checkCancellation()
        if save {
            do { try store.save(credentials) }
            catch { self.error = "Signed in, but Keychain could not save this Steam session." }
        }
        let licenses = try await cm.licenses()
        let apps = SteamApps(cm: cm)
        var games = Set<String>()
        for part in HL2Content.parts {
            try Task.checkCancellation()
            let access = try await apps.ownership(of: part.app, licenses: licenses)
            if access.owned { games.insert(part.folder) }
        }
        try Task.checkCancellation()
        restoring = false
        owned = games
        account = credentials.accountName
        prompt = ""
        resumeIfReady()
    }

    func download(_ game: String) {
        guard canDownload(game) else { return }
        guard source == HL2Content.root else {
            error = "Steam downloads use app storage. Disconnect the external game folder first."
            return
        }
        let missing = HL2Content.required(game).filter { !installed.contains($0.folder) }
        let preferred = cells.first { Int($0.id) == cell }
        guard cell == 0 || preferred != nil else {
            error = "Saved Steam region is unavailable. Select a download region."
            return
        }
        QuestTransfer.shared.start()
        pendingGame = game
        suspendedDuringTransfer = false
        downloadHost = ""
        active = game
        error = ""
        phase = "Preparing…"
        // Only request a short grace period for Steam manifests and the first
        // batch submission. The system transfer service owns the long download.
        preparation = UIApplication.shared.beginBackgroundTask(withName: "Steam download setup") { [weak self] in
            self?.endPreparation()
        }
        fraction = 0
        speed = 0
        transfer = Task { [cm] in
            var retryOnWake = false
            var completed = false
            do {
                if !(await cm.isLoggedOn), let credentials = try store.load() {
                    try await cm.connect()
                    _ = try await cm.logon(accountName: credentials.accountName, refreshToken: credentials.refreshToken,
                                           machineName: "Klepton on Apple Vision Pro")
                }
                try Task.checkCancellation()
                try await HL2Content.install(missing, root: HL2Content.root, cm: cm, cell: preferred, onHost: { host in
                    Task { @MainActor in
                        guard self.active == game else { return }
                        self.downloadHost = host
                        NSLog("[HL2 CDN] selected=%@ host=%@", self.region, host)
                    }
                }) { fraction, speed, phase in
                    Task { @MainActor in
                        guard self.active == game else { return }
                        self.endPreparation()
                        self.fraction = fraction
                        self.speed = speed
                        self.phase = phase
                    }
                }
                completed = true
            } catch {
                retryOnWake = suspendedDuringTransfer && !Task.isCancelled
                let detail = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                self.error = Task.isCancelled ? "Download paused. Select the cover to resume." : "Download failed. \(detail)"
            }
            endPreparation()
            if !retryOnWake {
                pendingGame = nil
                await BackgroundChunkFetcher.shared.stop(clearStaged: completed)
            }
            await scan(HL2Content.root)
            active = nil
            if retryOnWake {
                await cm.disconnect()
                resumeIfReady()
            }
        }
    }

    func pause() {
        pendingGame = nil
        transfer?.cancel()
    }
}

struct SteamMark: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 32, y: size.height / 32)
            context.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: 32, height: 32)), with: .color(.white))
            context.blendMode = .destinationOut
            var arm = Path()
            arm.move(to: CGPoint(x: 0, y: 18))
            arm.addLine(to: CGPoint(x: 11, y: 23))
            arm.addLine(to: CGPoint(x: 22, y: 11))
            context.stroke(arm, with: .color(.black), lineWidth: 4)
            for (x, y, r) in [(22.0, 11.0, 6.0), (11.0, 23.0, 4.0)] {
                context.stroke(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r)),
                               with: .color(.black), lineWidth: 2)
            }
        }
    }
}

struct HL2SteamView: View {
    @ObservedObject private var steam = HL2Steam.shared
    let close: () -> Void
    @State private var name = ""
    @State private var password = ""
    @State private var code = ""
    @State private var search = ""
    @State private var selecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                SteamMark().frame(width: 52, height: 52)
                Text("Steam").font(.largeTitle.bold())
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonBorderShape(.circle).accessibilityLabel("Close Steam")
            }
            Spacer()
            if !steam.account.isEmpty {
                Label(steam.account, systemImage: "person.crop.circle").font(.title)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                sessionButton("Sign out") {
                    steam.signOut()
                    name = ""
                }.disabled(steam.active != nil)
            } else if !steam.prompt.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.shield").font(.system(size: 72))
                    Text(steam.restoring ? "Steam" : "Steam Guard").font(.title.bold())
                }.frame(maxWidth: .infinity)
                Text(steam.prompt).font(.title3).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                if steam.codeRequired {
                    TextField("Steam Guard code", text: $code).autocorrectionDisabled()
                    Button("Verify") { steam.submit(code); code = "" }.disabled(code.isEmpty)
                        .buttonStyle(.borderedProminent).tint(.orange)
                } else { ProgressView().frame(maxWidth: .infinity) }
                Button { steam.cancelLogin(); code = "" } label: {
                    Text("Cancel").font(.title2.bold()).frame(width: 260, height: 42)
                }.buttonStyle(.borderedProminent).tint(.orange).frame(maxWidth: .infinity)
            } else {
                Text("Account name").font(.headline)
                TextField("Steam account name", text: $name).textContentType(.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("Password").font(.headline)
                SecureField("Password", text: $password).textContentType(.password)
                sessionButton("Sign in") {
                    steam.signIn(name.trimmingCharacters(in: .whitespaces), password: password)
                    password = ""
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
            }
            if !steam.error.isEmpty { Text(steam.error).foregroundStyle(.orange).font(.callout) }
            Spacer()
            Divider()
            HStack {
                Label("Download region", systemImage: "globe")
                Spacer()
                Button { search = ""; selecting = true } label: {
                    HStack { Text(steam.region).lineLimit(2); Image(systemName: "chevron.down") }
                }.disabled(steam.active != nil)
            }
            if steam.active != nil && !steam.downloadHost.isEmpty {
                Text("CDN: " + steam.downloadHost).font(.callout).textSelection(.enabled)
            } else {
                Text("Manual selection uses only servers in that Steam region.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(32)
        .onDisappear { password = ""; code = "" }
        .sheet(isPresented: $selecting) {
            NavigationStack {
                List {
                    row(0, "Automatic")
                    ForEach(steam.cells.filter { search.isEmpty ||
                        "\($0.name) \($0.region) \($0.countrycode)".localizedCaseInsensitiveContains(search)
                    }) { item in row(Int(item.id), item.name) }
                }
                .searchable(text: $search, prompt: "City, region or country")
                .navigationTitle("Download region")
                .toolbar { Button("Done") { selecting = false } }
            }.frame(width: 540, height: 620)
        }
    }

    private func sessionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.title2.bold()).frame(width: 260, height: 42)
        }
        .buttonStyle(.borderedProminent).tint(.orange)
        .frame(maxWidth: .infinity)
    }

    private func row(_ id: Int, _ title: String) -> some View {
        Button { steam.cell = id; selecting = false } label: {
            HStack {
                Text(title)
                Spacer()
                if steam.cell == id { Image(systemName: "checkmark").foregroundStyle(.orange) }
            }
        }
    }
}
#endif
