import AppKit
import Observation
import Security
import SesStudyosuKit

// Updates from GitHub Releases, Missing's Updater pattern (S-020):
// check -> download MissingSound.zip -> verify the signature against a fixed rule -> replace -> relaunch.
// release.sh publishes the zip. Data (sesler, metinler, ciktilar, modeller, runtime) lives in
// Application Support and stays; bootstrap runs on the next launch and adds any new packages.

enum UpdateConfig {
    /// "owner/repo" whose Releases carry MissingSound.zip.
    static let repo = "firewallstudio/missing-sound"
    static var releasesPage: URL { URL(string: "https://github.com/\(repo)/releases")! }
    /// Only a package matching this is installed: the bundle id and the SHA-1 of the firewallstudio
    /// release certificate ("Missing Code Signing", signing/Missing.pem in Missing). install.sh and
    /// release.sh use the same rule.
    static let codeRequirement =
        "identifier \"com.firewallstudio.sesstudyosu\" and certificate leaf = H\"C30DADBB306E2BACBDA0FC550D1091A02A92E7B9\""
    static let assetName = "MissingSound.zip"
    /// The bundle inside the zip, and the name an installed copy gets.
    static let appName = "Missing Sound.app"
    /// What the app was called up to 0.2.0. Those copies update from SesStudyosu.zip (release.sh
    /// still publishes it) and keep this file name until `Updater.adoptNewName` renames them.
    static let firstAppName = "SesStudyosu.app"
    static let allowedDownloadHosts: Set<String> = ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"]
}

struct ReleaseInfo: Equatable {
    let version: String
    /// The release text as published: English, then the same list under "## Türkçe".
    let body: String
    /// The part in the app's language.
    var notes: String { ReleaseNotes.text(body) }
    let zipURL: URL
    let page: URL
}

@Observable
final class Updater {
    enum State: Equatable {
        case idle, checking, upToDate, available, downloading, installing, failed(String)
    }

    private(set) var state: State = .idle
    private(set) var latest: ReleaseInfo?
    private(set) var lastCheck: Date?
    /// Download progress for the bottom-left panel.
    private(set) var downloaded: Int64 = 0
    private(set) var total: Int64 = 0
    private(set) var speed: Double?
    private(set) var remaining: Double?
    /// The in-window "Yeni sürüm" card; closed with "Sonra".
    var showPopup = false
    @ObservationIgnored private var rate = TransferRate()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var download: ZipDownload?

    var autoCheck: Bool = UserDefaults.standard.object(forKey: "update.auto") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoCheck, forKey: "update.auto")
            schedule()
        }
    }

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    var isBusy: Bool { state == .downloading || state == .installing }

    /// 20 s after launch, then every 6 hours, when automatic checks are on.
    func start() {
        schedule()
        guard autoCheck else { return }
        Task {
            try? await Task.sleep(for: .seconds(20))
            await check(userInitiated: false)
        }
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard autoCheck else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.check(userInitiated: false) } }
        }
        timer?.tolerance = 600
    }

    // MARK: Check

    func check(userInitiated: Bool) async {
        guard state != .checking, !isBusy else { return }
        state = .checking
        do {
            let info = try await Self.fetchLatest()
            lastCheck = .now
            latest = info
            let newer = Version.isNewer(info.version, than: currentVersion)
            state = newer ? .available : .upToDate
            // Automatic checks show the card once per version.
            if newer, !userInitiated, UserDefaults.standard.string(forKey: "update.notified") != info.version {
                UserDefaults.standard.set(info.version, forKey: "update.notified")
                showPopup = true
            }
        } catch {
            lastCheck = .now
            // A network error during an automatic check stays quiet.
            state = userInitiated ? .failed(error.localizedDescription) : .idle
        }
    }

    /// GitHub API first (with notes), then the releases/latest redirect (works past API limits).
    static func fetchLatest() async throws -> ReleaseInfo {
        do {
            return try await fetchFromAPI()
        } catch let apiError {
            do { return try await fetchFromRedirect() } catch { throw apiError }
        }
    }

    private static func fetchFromAPI() async throws -> ReleaseInfo {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(UpdateConfig.repo)/releases/latest")!,
                             cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("MissingSound-Updater", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            if status == 404 { throw UpdateError.message(L("No version has been published yet.", "Henüz yayınlanmış sürüm yok.")) }
            throw UpdateError.message("GitHub: \(json?["message"] as? String ?? "HTTP \(status)")")
        }
        guard let json, let tag = json["tag_name"] as? String else { throw UpdateError.message(L("Could not read GitHub's answer.", "GitHub cevabı okunamadı.")) }
        let assets = json["assets"] as? [[String: Any]] ?? []
        let dl = assets.first { ($0["name"] as? String) == UpdateConfig.assetName }
            .flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
            .flatMap(allowed) ?? downloadURL(tag: tag)
        let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? UpdateConfig.releasesPage
        return ReleaseInfo(version: Version.fromTag(tag), body: json["body"] as? String ?? "", zipURL: dl, page: page)
    }

    /// github.com/…/releases/latest redirects to …/releases/tag/v0.2.0
    private static func fetchFromRedirect() async throws -> ReleaseInfo {
        var req = URLRequest(url: URL(string: "https://github.com/\(UpdateConfig.repo)/releases/latest")!,
                             cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = "HEAD"
        req.setValue("MissingSound-Updater", forHTTPHeaderField: "User-Agent")
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let final = resp.url, final.path.contains("/releases/tag/") else {
            throw UpdateError.message(L("No version has been published yet.", "Henüz yayınlanmış sürüm yok."))
        }
        let tag = final.lastPathComponent
        return ReleaseInfo(version: Version.fromTag(tag), body: "", zipURL: downloadURL(tag: tag), page: final)
    }

    private static func downloadURL(tag: String) -> URL {
        URL(string: "https://github.com/\(UpdateConfig.repo)/releases/download/\(tag)/\(UpdateConfig.assetName)")!
    }

    private static func allowed(_ u: URL) -> URL? {
        u.scheme == "https" && UpdateConfig.allowedDownloadHosts.contains(u.host ?? "") ? u : nil
    }

    // MARK: Install

    /// Download, unpack, verify, replace, relaunch. `beforeRelaunch` runs first (the engine shuts down).
    func install(beforeRelaunch: @escaping () -> Void) {
        guard let info = latest, !isBusy else { return }
        showPopup = false
        state = .downloading
        downloaded = 0
        total = 0
        speed = nil
        remaining = nil
        rate.reset()
        Task { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appending(path: "MissingSoundUpdate-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { try? fm.removeItem(at: work) }
            do {
                try fm.createDirectory(at: work, withIntermediateDirectories: true)
                let zip = work.appending(path: "update.zip")
                let d = ZipDownload { [weak self] done, total in self?.progress(done, total) }
                download = d
                try await d.run(info.zipURL, to: zip)
                download = nil

                state = .installing
                try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
                let newApp = work.appending(path: UpdateConfig.appName)
                guard fm.fileExists(atPath: newApp.path) else { throw UpdateError.message(L("The package has no \(UpdateConfig.appName).", "Paketin içinde \(UpdateConfig.appName) yok.")) }
                try Self.verify(newApp)
                // The signed bundle's version must be the published one, and newer.
                let newVersion = Bundle(url: newApp)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                guard newVersion == info.version, Version.isNewer(newVersion, than: currentVersion) else {
                    throw UpdateError.message(L("The version in the package (\(newVersion)) is not the expected one.", "Paketteki sürüm (\(newVersion)) beklenenle uyuşmuyor."))
                }
                _ = try? Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])
                let current = Bundle.main.bundleURL
                try Self.replace(current, with: newApp)
                beforeRelaunch()
                Self.relaunch(current)
            } catch {
                download = nil
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// Snapshot mode: show a state without the network.
    func preview(_ s: State, latest info: ReleaseInfo?, downloaded d: Int64 = 0, total t: Int64 = 0, speed v: Double? = nil) {
        state = s
        latest = info
        downloaded = d
        total = t
        speed = v
        remaining = v.map { Double(t - d) / $0 }
        lastCheck = info == nil ? nil : .now
    }

    func cancelDownload() {
        download?.cancel()
    }

    private func progress(_ done: Int64, _ all: Int64) {
        downloaded = done
        total = all
        speed = rate.update(bytes: done)
        remaining = rate.remaining(total: all)
    }

    /// The old app goes to the Trash (a way back), the new one takes its place.
    private static func replace(_ current: URL, with newApp: URL) throws {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            throw UpdateError.message(L("Cannot write to the folder \(current.deletingLastPathComponent().path).", "\(current.deletingLastPathComponent().path) klasörüne yazılamıyor."))
        }
        var trashed: NSURL?
        try fm.trashItem(at: current, resultingItemURL: &trashed)
        do {
            try fm.copyItem(at: newApp, to: current)
        } catch {
            if let back = trashed as URL? { try? fm.moveItem(at: back, to: current) }
            throw error
        }
    }

    /// A copy still called SesStudyosu.app (installed before the rename, or updated by a 0.2.0
    /// updater) becomes "Missing Sound.app" in the same folder and starts again from there.
    /// Nothing happens when that name is taken or the folder cannot be written.
    static func adoptNewName() {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        guard current.lastPathComponent == UpdateConfig.firstAppName else { return }
        let renamed = current.deletingLastPathComponent().appending(path: UpdateConfig.appName, directoryHint: .isDirectory)
        guard !fm.fileExists(atPath: renamed.path), (try? fm.moveItem(at: current, to: renamed)) != nil else { return }
        relaunch(renamed)
    }

    private static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    private static func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            throw UpdateError.message(L("\((tool as NSString).lastPathComponent) failed (\(p.terminationStatus)).", "\((tool as NSString).lastPathComponent) hata verdi (\(p.terminationStatus))."))
        }
    }

    /// Is the new app's signature valid and made with the release certificate? The rule is fixed
    /// (UpdateConfig.codeRequirement); it does not look at how the running copy was signed.
    static func verify(_ newApp: URL) throws {
        var codeRef: SecStaticCode?
        guard SecStaticCodeCreateWithPath(newApp as CFURL, [], &codeRef) == errSecSuccess, let code = codeRef else {
            throw UpdateError.message(L("Could not read the new version's signature.", "Yeni sürümün imzası okunamadı."))
        }
        var reqRef: SecRequirement?
        guard SecRequirementCreateWithString(UpdateConfig.codeRequirement as CFString, [], &reqRef) == errSecSuccess,
              let req = reqRef else {
            throw UpdateError.message(L("Could not read the new version's signature.", "Yeni sürümün imzası okunamadı."))
        }
        // kSecCSCheckAllArchitectures | kSecCSCheckNestedCode
        let status = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: (1 << 0) | (1 << 3)), req)
        if status == errSecCSReqFailed { throw UpdateError.message(L("The new version is signed with a different certificate; it was not installed.", "Yeni sürüm farklı bir sertifikayla imzalanmış, yüklenmedi.")) }
        guard status == errSecSuccess else { throw UpdateError.message(L("The new version's signature is not valid.", "Yeni sürümün imzası geçersiz.")) }
    }
}

enum UpdateError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}

/// One file download with byte progress (URLSession's async API gives none).
nonisolated final class ZipDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @MainActor (Int64, Int64) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var target: URL?
    private var task: URLSessionDownloadTask?
    private let lock = NSLock()

    init(onProgress: @escaping @MainActor (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func run(_ url: URL, to file: URL) async throws {
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            lock.withLock {
                continuation = c
                target = file
                task = session.downloadTask(with: url)
            }
            task?.resume()
        }
    }

    func cancel() { lock.withLock { task }?.cancel() }

    private func finish(_ result: Result<Void, Error>) {
        let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            defer { continuation = nil }
            return continuation
        }
        c?.resume(with: result)
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let cb = onProgress
        Task { @MainActor in cb(totalBytesWritten, max(totalBytesExpectedToWrite, 0)) }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(.failure(UpdateError.message(L("Download failed (HTTP \(http.statusCode)).", "İndirme başarısız (HTTP \(http.statusCode))."))))
            return
        }
        guard let target = lock.withLock({ target }) else { return }
        do {
            try FileManager.default.moveItem(at: location, to: target)
            finish(.success(()))
        } catch {
            finish(.failure(error))
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let cancelled = (error as? URLError)?.code == .cancelled
            finish(.failure(cancelled ? UpdateError.message(L("Download stopped.", "İndirme durduruldu.")) : error))
        }
    }
}
