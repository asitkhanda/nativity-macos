import CryptoKit
import Foundation

/// Downloads the feature packs from the mirror (Cloudflare R2) and installs them.
///
/// Downloads run in a background session, so they carry on when the app is left, and finish even if the system has closed the
/// app. Each file is checked against its checksum as it arrives and kept in a staging folder; the pack appears in `Packs/<name>`
/// only when every file is in place. After a cancel or a dropped connection the next try keeps what is already there.
@MainActor @Observable
final class PackStore {
    static let shared = PackStore()
    static let sessionID = "space.asit.nativity.packs"

    enum State: Equatable {
        case idle
        /// Fraction done, 0 to 1.
        case downloading(Double)
        case failed(String)
    }

    private(set) var states: [FeaturePack: State] = [:]
    /// The newest version of each pack on the mirror, once it has been looked up.
    private(set) var latestVersion: [FeaturePack: Int] = [:]
    @ObservationIgnored fileprivate var backgroundCompletion: (() -> Void)?
    @ObservationIgnored private let engine = PackEngine()

    private init() {
        engine.onUpdate = { [weak self] pack, state in Task { @MainActor in self?.apply(pack, state) } }
        engine.onSessionEvents = { [weak self] in
            Task { @MainActor in self?.backgroundCompletion?(); self?.backgroundCompletion = nil }
        }
        engine.start()
    }

    func state(_ pack: FeaturePack) -> State { states[pack] ?? .idle }

    func get(_ pack: FeaturePack) {
        if case .downloading = state(pack) { return }
        states[pack] = .downloading(0)
        updateScreenLock()
        Task { await engine.begin(pack) }
    }

    /// Stops the download. What was already fetched is kept for the next try.
    func cancel(_ pack: FeaturePack) {
        engine.cancel(pack)
        states[pack] = .idle
        updateScreenLock()
    }

    /// Deletes an installed pack to free its space.
    func remove(_ pack: FeaturePack) {
        engine.cancel(pack)
        try? FileManager.default.removeItem(at: pack.directory)
        states[pack] = .idle
        updateScreenLock()
        unloadModels(pack)
    }

    /// True when the mirror has a newer version of an installed pack.
    func updateAvailable(_ pack: FeaturePack) -> Bool {
        guard pack.isInstalled, let latest = latestVersion[pack] else { return false }
        return latest > pack.installedVersion
    }

    /// Looks up the newest versions on the mirror. Quiet when there is no connection.
    func refreshLatest() async {
        guard let manifest = try? await PackEngine.fetchManifest() else { return }
        for pack in FeaturePack.allCases { if let p = manifest.packs[pack.rawValue] { latestVersion[pack] = p.version } }
    }

    fileprivate func setBackgroundCompletion(_ handler: @escaping () -> Void) { backgroundCompletion = handler }

    private func apply(_ pack: FeaturePack, _ state: State) {
        // A progress tick that arrives after the download was cancelled must not bring the bar back.
        if case .downloading = state, engine.isCancelled(pack) { return }
        states[pack] = state
        updateScreenLock()
        if state == .idle { unloadModels(pack) }
        #if DEBUG
        switch state {
        case .downloading: break
        default: NSLog("PACK %@ -> %@ installed=%d", pack.rawValue, String(describing: state), pack.isInstalled ? 1 : 0)
        }
        #endif
    }

    private func updateScreenLock() {
        let busy = states.values.contains { if case .downloading = $0 { return true } else { return false } }
        Platform.keepAwake(busy)
    }

    /// A model that was loaded from a pack must be let go when the pack changes.
    private func unloadModels(_ pack: FeaturePack) {
    }
}

extension AppDelegate {
    /// Called by the system when a pack download finished while the app was closed or in the background.
    @MainActor func handlePackSessionEvents(_ handler: @escaping () -> Void) { PackStore.shared.setBackgroundCompletion(handler) }
}

extension FeaturePack {
    /// The pack version that was installed, or 0 for one that was copied in by hand.
    var installedVersion: Int {
        (try? String(contentsOf: directory.appendingPathComponent(".version"), encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
    }
}

/// The part that talks to the system's download service. It is not tied to the main actor, because the system calls it from its
/// own queue, sometimes while the app is not on screen.
final class PackEngine: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var onUpdate: (@Sendable (FeaturePack, PackStore.State) -> Void)?
    var onSessionEvents: (@Sendable () -> Void)?

    private var session: URLSession!
    private let lock = NSLock()
    private var manifests: [FeaturePack: PackManifest.Pack] = [:]
    private var doneBytes: [FeaturePack: Int64] = [:]              // bytes of files already checked and in place
    private var inflight: [Int: (pack: FeaturePack, bytes: Int64)] = [:]
    private var attempts: [String: Int] = [:]                      // "pack|path" -> tries so far
    private var verifiedOK: Set<Int> = []                          // task ids whose file passed the check
    private var cancelledPacks: Set<FeaturePack> = []
    private var finishing: Set<FeaturePack> = []
    private var lastReported: [FeaturePack: Double] = [:]

    /// Where packs are fetched from: the first mirror in the catalog.
    static var mirror: URL? {
        #if DEBUG
        // `-packmirror <url>` points at another address, to see what a failure looks like.
        if let i = CommandLine.arguments.firstIndex(of: "-packmirror"), i + 1 < CommandLine.arguments.count { return URL(string: CommandLine.arguments[i + 1]) }
        #endif
        return OfflineCatalog.shared.mirrorBases.first
    }

    func isCancelled(_ pack: FeaturePack) -> Bool { lock.withLock { cancelledPacks.contains(pack) } }

    // MARK: Session

    func start() {
        #if os(macOS)
        // The Mac app stays alive in the menu bar, and the system's background download service is many times slower than a normal
        // connection (measured: 1.5 MB/s against 10 MB/s for the same file), so downloads here use a normal session.
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        #else
        let config = URLSessionConfiguration.background(withIdentifier: PackStore.sessionID)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        #endif
        config.waitsForConnectivity = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        // Pick up downloads that were running when the app last closed.
        session.getAllTasks { [weak self] tasks in
            guard let self else { return }
            var seen: Set<FeaturePack> = []
            for task in tasks {
                guard let key = Self.parse(task.taskDescription), !seen.contains(key.pack), let manifest = self.loadStagedManifest(key.pack) else { continue }
                seen.insert(key.pack)
                self.lock.withLock { self.manifests[key.pack] = manifest; self.doneBytes[key.pack] = self.stagedBytes(key.pack, manifest) }
            }
            for task in tasks {
                guard let key = Self.parse(task.taskDescription) else { continue }
                self.lock.withLock { self.inflight[task.taskIdentifier] = (key.pack, task.countOfBytesReceived) }
            }
            for pack in seen { self.report(pack, force: true) }
        }
    }

    // MARK: Starting

    enum Failure: Error { case text(String) }

    /// The pack list with its signature (packs.json.sig, base64), checked against the key built into the app. The files in a pack are
    /// trusted only through the checksums in this list, so an unsigned or altered list means nothing is downloaded.
    static func fetchVerifiedManifest(from base: URL) async throws -> (data: Data, manifest: PackManifest) {
        func get(_ name: String) async throws -> Data {
            var request = URLRequest(url: base.appendingPathComponent(name))
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { throw Failure.text("The pack list could not be loaded.") }
            return data
        }
        async let list = get("packs.json")
        async let sig = get("packs.json.sig")
        let (data, signature) = try await (list, sig)
        do { return (data, try PackManifest.verified(data: data, signature: signature, trustedKeys: Self.trustedKeys)) }
        catch PackManifest.VerificationError.unsigned { throw Failure.text("The pack list is not signed by Nativity, so nothing was downloaded.") }
    }

    /// The keys whose signature is accepted on the pack list. Debug builds can add one with `NV_PACKS_KEY` (hex), to test a local mirror.
    static var trustedKeys: [String] {
        #if DEBUG
        if let extra = ProcessInfo.processInfo.environment["NV_PACKS_KEY"] { return PackManifest.trustedKeys + [extra] }
        #endif
        return PackManifest.trustedKeys
    }

    static func fetchManifest() async throws -> PackManifest {
        guard let base = PackEngine.mirror else { throw Failure.text("No download address is set up.") }
        return try await fetchVerifiedManifest(from: base).manifest
    }

    func begin(_ pack: FeaturePack) async {
        lock.withLock { cancelledPacks.remove(pack); attempts = attempts.filter { !$0.key.hasPrefix(pack.rawValue + "|") } }
        do {
            guard let base = PackEngine.mirror else { throw Failure.text("No download address is set up.") }
            let (data, manifest) = try await Self.fetchVerifiedManifest(from: base)
            guard let entry = manifest.packs[pack.rawValue] else { throw Failure.text("This pack is not published yet.") }
            guard entry.isSafe else { throw Failure.text("The pack list looks wrong, so nothing was downloaded.") }

            let fm = FileManager.default
            let staging = Self.staging(pack)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try data.write(to: staging.appendingPathComponent(".manifest.json"))
            lock.withLock { manifests[pack] = entry }

            // Files already in place and correct are kept; the rest are fetched.
            var missing: [PackManifest.File] = []
            var done: Int64 = 0
            for file in entry.files {
                let dest = staging.appendingPathComponent(file.path)
                if let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, Int64(size) == file.size, (try? Self.sha256(of: dest)) == file.sha256 { done += file.size }
                else { missing.append(file) }
            }
            lock.withLock { doneBytes[pack] = done }

            let need = missing.reduce(Int64(0)) { $0 + $1.size }
            let have = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                .volumeAvailableCapacityForImportantUsage ?? Int64.max
            if have < Int64(Double(need) * 1.15) { throw Failure.text("Not enough space on this \(Platform.device). About \(need / 1_000_000) MB is needed.") }

            if missing.isEmpty { finalize(pack); return }
            // Tasks already running for this pack (after a relaunch) are left alone.
            let running = await runningTasks(for: pack)
            for file in missing where !running.contains(file.path) { startTask(pack, file, base: base) }
            report(pack, force: true)
        } catch Failure.text(let message) {
            onUpdate?(pack, .failed(message))
        } catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(e.code) {
            onUpdate?(pack, .failed("No connection. Check your internet and try again. What was downloaded is kept."))
        } catch {
            onUpdate?(pack, .failed("The download could not start (\(error.localizedDescription))."))
        }
    }

    private func runningTasks(for pack: FeaturePack) async -> Set<String> {
        await withCheckedContinuation { c in
            session.getAllTasks { tasks in
                c.resume(returning: Set(tasks.compactMap { t in
                    guard let key = Self.parse(t.taskDescription), key.pack == pack, t.state != .completed else { return nil }
                    return key.path
                }))
            }
        }
    }

    private func startTask(_ pack: FeaturePack, _ file: PackManifest.File, base: URL, resume: Data? = nil) {
        let staging = Self.staging(pack)
        let resumeFile = staging.appendingPathComponent("\(file.sha256).resume")
        let data = resume ?? (try? Data(contentsOf: resumeFile))
        try? FileManager.default.removeItem(at: resumeFile)
        let task = data.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: base.appendingPathComponent(file.sha256))
        task.taskDescription = "\(pack.rawValue)|\(file.path)|\(file.sha256)|\(file.size)"
        lock.withLock { inflight[task.taskIdentifier] = (pack, 0) }
        task.resume()
    }

    func cancel(_ pack: FeaturePack) {
        lock.withLock { _ = cancelledPacks.insert(pack) }
        session.getAllTasks { tasks in
            for task in tasks {
                guard let key = Self.parse(task.taskDescription), key.pack == pack, let t = task as? URLSessionDownloadTask else { continue }
                t.cancel(byProducingResumeData: { data in
                    guard let data else { return }
                    try? data.write(to: Self.staging(pack).appendingPathComponent("\(key.sha).resume"))
                })
            }
        }
    }

    // MARK: Delegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = Self.parse(downloadTask.taskDescription) else { return }
        lock.withLock { inflight[downloadTask.taskIdentifier] = (key.pack, totalBytesWritten) }
        report(key.pack, force: false)
    }

    /// The system deletes its copy when this returns, so the file is checked and moved right here.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = Self.parse(downloadTask.taskDescription) else { return }
        var ok = (downloadTask.response as? HTTPURLResponse)?.statusCode == 200
            && Int64((try? location.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1) == key.size
            && (try? Self.sha256(of: location)) == key.sha
        #if DEBUG
        // `-packflaky` makes the first two tries at every file fail the check, to see the retries work.
        if CommandLine.arguments.contains("-packflaky"), lock.withLock({ attempts["\(key.pack.rawValue)|\(key.path)", default: 0] }) < 2 { ok = false }
        #endif
        guard ok else { return }
        let dest = Self.staging(key.pack).appendingPathComponent(key.path)
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        if (try? FileManager.default.moveItem(at: location, to: dest)) != nil { lock.withLock { _ = verifiedOK.insert(downloadTask.taskIdentifier) } }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let key = Self.parse(task.taskDescription) else { return }
        let (good, cancelled): (Bool, Bool) = lock.withLock {
            inflight[task.taskIdentifier] = nil
            return (verifiedOK.remove(task.taskIdentifier) != nil, cancelledPacks.contains(key.pack))
        }
        if good {
            lock.withLock { doneBytes[key.pack, default: 0] += key.size }
            if allFilesPresent(key.pack) { finalize(key.pack) } else { report(key.pack, force: true) }
            return
        }
        if cancelled { return }
        let nsError = error as NSError?
        if nsError?.code == NSURLErrorCancelled { return }
        // Something went wrong with this file: try it again, a few times, before giving up.
        let id = "\(key.pack.rawValue)|\(key.path)"
        let tries = lock.withLock { () -> Int in attempts[id, default: 0] += 1; return attempts[id] ?? 1 }
        if tries >= 4 {
            let offline = nsError?.code == NSURLErrorNotConnectedToInternet || nsError?.code == NSURLErrorDataNotAllowed
            onUpdate?(key.pack, .failed(offline ? "No connection. Check your internet and try again. What was downloaded is kept."
                                                 : "The download did not complete. Try again."))
            return
        }
        guard let base = PackEngine.mirror else { return }
        let file = PackManifest.File(path: key.path, size: key.size, sha256: key.sha)
        let resume = nsError?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        startTask(key.pack, file, base: base, resume: error == nil ? nil : resume)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) { onSessionEvents?() }

    // MARK: Progress and finishing

    private func report(_ pack: FeaturePack, force: Bool) {
        let fraction: Double? = lock.withLock {
            guard let total = manifests[pack]?.sizeBytes, total > 0, !cancelledPacks.contains(pack) else { return nil }
            let live = inflight.values.filter { $0.pack == pack }.reduce(Int64(0)) { $0 + $1.bytes }
            let f = min(1, Double((doneBytes[pack] ?? 0) + live) / Double(total))
            if !force, let last = lastReported[pack], abs(f - last) < 0.005 { return nil }
            lastReported[pack] = f
            return f
        }
        if let fraction { onUpdate?(pack, .downloading(fraction)) }
    }

    private func allFilesPresent(_ pack: FeaturePack) -> Bool {
        guard let manifest = lock.withLock({ manifests[pack] }) ?? loadStagedManifest(pack) else { return false }
        let staging = Self.staging(pack)
        return manifest.files.allSatisfy { f in
            Int64((try? staging.appendingPathComponent(f.path).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1) == f.size
        }
    }

    /// Every file is in place and checked: the staging folder becomes the pack.
    private func finalize(_ pack: FeaturePack) {
        let (shouldRun, known) = lock.withLock { () -> (Bool, PackManifest.Pack?) in
            if finishing.contains(pack) { return (false, nil) }
            finishing.insert(pack)
            return (true, manifests[pack])
        }
        guard shouldRun else { return }
        defer { lock.withLock { _ = finishing.remove(pack) } }
        guard let manifest = known ?? loadStagedManifest(pack) else { return }
        let fm = FileManager.default
        let staging = Self.staging(pack), final = pack.directory
        do {
            for leftover in (try? fm.contentsOfDirectory(atPath: staging.path)) ?? [] where leftover == ".manifest.json" || leftover.hasSuffix(".resume") {
                try? fm.removeItem(at: staging.appendingPathComponent(leftover))
            }
            if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
            try fm.moveItem(at: staging, to: final)
            try "\(manifest.version)".write(to: final.appendingPathComponent(".version"), atomically: true, encoding: .utf8)
            var values = URLResourceValues(); values.isExcludedFromBackup = true
            var url = final
            try? url.setResourceValues(values)
            lock.withLock { manifests[pack] = nil; doneBytes[pack] = nil; lastReported[pack] = nil }
            onUpdate?(pack, .idle)
        } catch {
            onUpdate?(pack, .failed("The pack could not be installed (\(error.localizedDescription))."))
        }
    }

    // MARK: Helpers

    static func staging(_ pack: FeaturePack) -> URL {
        pack.directory.deletingLastPathComponent().appendingPathComponent("\(pack.rawValue).staging", isDirectory: true)
    }

    private func loadStagedManifest(_ pack: FeaturePack) -> PackManifest.Pack? {
        guard let data = try? Data(contentsOf: Self.staging(pack).appendingPathComponent(".manifest.json")) else { return nil }
        return (try? JSONDecoder().decode(PackManifest.self, from: data))?.packs[pack.rawValue]
    }

    private func stagedBytes(_ pack: FeaturePack, _ manifest: PackManifest.Pack) -> Int64 {
        let staging = Self.staging(pack)
        return manifest.files.reduce(Int64(0)) { sum, f in
            let size = Int64((try? staging.appendingPathComponent(f.path).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1)
            return sum + (size == f.size ? f.size : 0)
        }
    }

    private static func parse(_ description: String?) -> (pack: FeaturePack, path: String, sha: String, size: Int64)? {
        guard let parts = description?.components(separatedBy: "|"), parts.count == 4, let pack = FeaturePack(rawValue: parts[0]), let size = Int64(parts[3]) else { return nil }
        return (pack, parts[1], parts[2], size)
    }

    /// SHA-256 of a file, read in pieces so a 200 MB file never sits in memory.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data? = try autoreleasepool { try handle.read(upToCount: 4 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
