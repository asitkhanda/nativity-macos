import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Downloads, verifies and stores the offline model files.
///
/// Downloads run in a background session, so they carry on when the app is closed or the phone locks. Every file is checked
/// against the SHA-256 in the bundled catalog before it is used, and a model only counts as installed once all of its files pass.
@MainActor @Observable
final class OfflineModelStore: NSObject {
    static let shared = OfflineModelStore()

    enum State: Equatable {
        case notInstalled
        case downloading(Double)
        case verifying
        case installed
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    /// Large downloads wait for Wi-Fi unless this is switched on.
    var allowsCellular: Bool {
        didSet { UserDefaults.standard.set(allowsCellular, forKey: "offline.cellular") }
    }

    @ObservationIgnored private var received: [String: Int64] = [:]          // "package|file" -> bytes so far
    @ObservationIgnored private var verified: [String: Set<String>] = [:]    // package -> verified file names
    @ObservationIgnored private var resumeData: [String: Data] = [:]
    @ObservationIgnored private var packages: [String: OfflinePackage] = [:]
    @ObservationIgnored fileprivate var backgroundCompletion: (() -> Void)?
    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored private var mirrorChoice: (url: URL?, at: Date)?

    private static let sessionID = "space.asit.nativity.models"

    private override init() {
        allowsCellular = !Platform.hasMobileData || UserDefaults.standard.bool(forKey: "offline.cellular")
        super.init()
        #if os(macOS)
        // See PackEngine: the system's background download service is far slower than a normal session, and the Mac app stays alive.
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        #else
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        #endif
        config.waitsForConnectivity = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        // Pick up downloads that were running when the app last closed.
        session.getAllTasks { tasks in
            Task { @MainActor in
                for task in tasks {
                    guard let key = Self.parse(task.taskDescription), let pkg = Self.package(id: key.package) else { continue }
                    self.packages[pkg.id] = pkg
                    if self.states[pkg.id] == nil { self.states[pkg.id] = .downloading(0) }
                }
            }
        }
    }

    // MARK: Where things live

    nonisolated private static var root: URL {
        let base = try! FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("Offline", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true  // large and re-downloadable
        var d = dir; try? d.setResourceValues(values)
        return dir
    }

    nonisolated static func directory(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
    nonisolated private static func staging(_ id: String) -> URL { root.appendingPathComponent(id + ".partial", isDirectory: true) }
    nonisolated private static func marker(_ id: String) -> URL { directory(id).appendingPathComponent(".complete") }

    nonisolated private static func package(id: String) -> OfflinePackage? {
        if id == "accurate" { return OfflineCatalog.shared.accurate.files.isEmpty ? nil : OfflinePackage(tier: .accurate, language: nil, files: OfflineCatalog.shared.accurate.files) }
        if id == "english-parakeet" { return OfflineCatalog.shared.package(.english, language: "en") }
        if id == "sravaani" { return OfflineCatalog.shared.vaani.map { OfflinePackage(tier: .vaani, language: nil, files: $0.files) } }
        if id.hasPrefix("lite-") { return OfflineCatalog.shared.package(.lite, language: String(id.dropFirst("lite-".count))) }
        guard id.hasPrefix("quick-") else { return nil }
        return OfflineCatalog.shared.package(.quick, language: String(id.dropFirst("quick-".count)))
    }

    nonisolated private static func parse(_ description: String?) -> (package: String, file: String)? {
        guard let parts = description?.split(separator: "|", maxSplits: 1).map(String.init), parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    // MARK: State

    func state(_ pkg: OfflinePackage) -> State {
        if let s = states[pkg.id] { return s }
        return FileManager.default.fileExists(atPath: Self.marker(pkg.id).path) ? .installed : .notInstalled
    }

    func isInstalled(_ pkg: OfflinePackage) -> Bool { state(pkg) == .installed }
    func directory(_ pkg: OfflinePackage) -> URL { Self.directory(pkg.id) }

    private func progress(_ pkg: OfflinePackage) -> Double {
        let got = pkg.files.reduce(Int64(0)) { $0 + (received["\(pkg.id)|\($1.name)"] ?? 0) }
        return min(1, Double(got) / Double(max(1, pkg.totalBytes)))
    }

    // MARK: Actions

    /// `quietly` is for the Mac's background fetch of every model. Anything the person starts themselves clears the note that they
    /// once deleted this model, so the background fetch will keep it from then on.
    func download(_ pkg: OfflinePackage, quietly: Bool = false) {
        #if os(macOS)
        if !quietly { BackgroundModels.shared.noteWanted(pkg.id) }
        #endif
        if isInstalled(pkg) { return }
        if case .downloading = state(pkg) { return }
        // Check there is room first: the file is verified and moved after it arrives, so allow some headroom.
        if let free = try? Self.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < Int64(Double(pkg.totalBytes) * 1.3) {
            states[pkg.id] = .failed("Not enough free space. This model needs about \(ByteFormat.megabytes(Int64(Double(pkg.totalBytes) * 1.3))) free.")
            return
        }
        packages[pkg.id] = pkg
        states[pkg.id] = .downloading(progress(pkg))
        let dir = Self.staging(pkg.id)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        verified[pkg.id] = verified[pkg.id] ?? []
        // Pick the fastest server first. How fast a server is depends on where the phone is, so it is measured, not assumed.
        Task {
            // Timing the servers moves a few megabytes, so with many downloads in a row the answer is reused for ten minutes.
            let mirror: URL?
            if let c = self.mirrorChoice, Date().timeIntervalSince(c.at) < 600 { mirror = c.url }
            else { mirror = await Self.fastestMirror(for: pkg); self.mirrorChoice = (mirror, Date()) }
            self.startTasks(pkg, mirror: mirror)
        }
    }

    private func startTasks(_ pkg: OfflinePackage, mirror: URL?) {
        guard case .downloading = state(pkg) else { return }  // cancelled while the servers were being timed
        for file in pkg.files where !(verified[pkg.id]?.contains(file.name) ?? false) {
            let key = "\(pkg.id)|\(file.name)"
            let task: URLSessionDownloadTask
            if let data = resumeData[key] {
                task = session.downloadTask(withResumeData: data)
                resumeData[key] = nil
            } else {
                var request = URLRequest(url: mirror.map { $0.appendingPathComponent(file.sha256) } ?? file.url)
                request.allowsCellularAccess = allowsCellular
                task = session.downloadTask(with: request)
            }
            task.taskDescription = key
            task.resume()
        }
    }

    /// Times a 4 MB sample of the biggest file from each mirror and from the original address, and returns the mirror to use,
    /// or nil to use the original address.
    ///
    /// A tiny request goes first to open the connection, so the timed request measures how fast the data flows and not the one-off
    /// delay of connecting. Our own mirror is preferred: it is chosen unless it is clearly slower than the original.
    nonisolated private static func fastestMirror(for pkg: OfflinePackage) async -> URL? {
        let mirrors = OfflineCatalog.shared.mirrorBases
        guard !mirrors.isEmpty, let probe = pkg.files.max(by: { $0.size < $1.size }) else { return nil }
        #if DEBUG
        // `-source mirror|origin` forces one or the other, to compare them.
        if let i = CommandLine.arguments.firstIndex(of: "-source"), i + 1 < CommandLine.arguments.count {
            return CommandLine.arguments[i + 1] == "mirror" ? mirrors[0] : nil
        }
        #endif
        let candidates: [URL] = mirrors.map { $0.appendingPathComponent(probe.sha256) } + [probe.url]
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let sample = 4_000_000
        let speeds: [Double?] = await withTaskGroup(of: (Int, Double?).self) { group in
            for (i, url) in candidates.enumerated() {
                group.addTask {
                    func range(_ bytes: String) -> URLRequest {
                        var r = URLRequest(url: url)
                        r.setValue("bytes=\(bytes)", forHTTPHeaderField: "Range")
                        return r
                    }
                    guard (try? await session.data(for: range("0-0"))) != nil else { return (i, nil) }
                    let start = Date()
                    guard let (data, response) = try? await session.data(for: range("1-\(sample)")),
                          let http = response as? HTTPURLResponse, http.statusCode == 206 || http.statusCode == 200, data.count > 500_000 else { return (i, nil) }
                    return (i, Double(data.count) / max(0.001, Date().timeIntervalSince(start)))
                }
            }
            var out = [Double?](repeating: nil, count: candidates.count)
            for await (i, speed) in group { out[i] = speed }
            return out
        }
        let original = speeds.last ?? nil
        // The first mirror that works and is not clearly slower than the original wins; if none qualifies, the original is used.
        let choice = mirrors.indices.first { i in
            guard let mine = speeds[i] else { return false }
            return original == nil || mine >= 0.5 * (original ?? 0)
        }
        #if DEBUG
        Diagnostics.log("offline download source: \(choice.map { mirrors[$0].absoluteString } ?? "original address")")
        NSLog("offline download source: %@ (speeds: %@)", choice.map { mirrors[$0].absoluteString } ?? "original address",
              speeds.map { $0.map { String(format: "%.1f MB/s", $0 / 1e6) } ?? "failed" }.joined(separator: ", "))
        #endif
        return choice.map { mirrors[$0] }
    }

    func cancel(_ pkg: OfflinePackage) {
        session.getAllTasks { tasks in
            for t in tasks where Self.parse(t.taskDescription)?.package == pkg.id { t.cancel() }
        }
        received = received.filter { !$0.key.hasPrefix(pkg.id + "|") }
        verified[pkg.id] = nil
        try? FileManager.default.removeItem(at: Self.staging(pkg.id))
        states[pkg.id] = .notInstalled
    }

    func delete(_ pkg: OfflinePackage) {
        #if os(macOS)
        BackgroundModels.shared.noteRemoved(pkg.id)
        #endif
        cancel(pkg)
        try? FileManager.default.removeItem(at: Self.directory(pkg.id))
        states[pkg.id] = .notInstalled
        OfflineEngine.shared.unload()
    }

    // MARK: Verifying and installing

    private func fileArrived(package id: String, name: String) {
        guard let pkg = packages[id] ?? Self.package(id: id), let file = pkg.files.first(where: { $0.name == name }) else { return }
        packages[id] = pkg
        let url = Self.staging(id).appendingPathComponent(name)
        states[id] = .verifying
        Task.detached(priority: .utility) {
            let ok = Self.sha256(of: url) == file.sha256
            await MainActor.run {
                if ok {
                    self.verified[id, default: []].insert(name)
                    if self.verified[id]?.count == pkg.files.count { self.install(pkg) }
                    else { self.states[id] = .downloading(self.progress(pkg)) }
                } else {
                    try? FileManager.default.removeItem(at: url)
                    self.received["\(id)|\(name)"] = nil
                    self.states[id] = .failed("A file did not download correctly. Please try again.")
                }
            }
        }
    }

    private func install(_ pkg: OfflinePackage) {
        let final = Self.directory(pkg.id)
        try? FileManager.default.removeItem(at: final)
        do {
            try FileManager.default.moveItem(at: Self.staging(pkg.id), to: final)
            try Data("ok".utf8).write(to: Self.marker(pkg.id))
            states[pkg.id] = .installed
            verified[pkg.id] = nil
        } catch {
            states[pkg.id] = .failed("Could not save the model. Check that your \(Platform.device) has enough free space.")
        }
    }

    /// SHA-256 of a file, read in pieces so a 650 MB model never has to sit in memory.
    nonisolated private static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try? handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension OfflineModelStore: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let key = Self.parse(downloadTask.taskDescription) else { return }
        Task { @MainActor in
            self.received["\(key.package)|\(key.file)"] = totalBytesWritten
            if let pkg = self.packages[key.package] ?? Self.package(id: key.package), case .downloading = self.state(pkg) {
                self.packages[pkg.id] = pkg
                self.states[pkg.id] = .downloading(self.progress(pkg))
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = Self.parse(downloadTask.taskDescription) else { return }
        // The temporary file disappears when this method returns, so it is moved straight away.
        let dir = Self.staging(key.package)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(key.file)
        try? FileManager.default.removeItem(at: dest)
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            Task { @MainActor in self.states[key.package] = .failed("The download did not complete. Please try again.") }
            return
        }
        Task { @MainActor in self.fileArrived(package: key.package, name: key.file) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = Self.parse(task.taskDescription) else { return }
        let nsError = error as NSError
        let resume = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        Task { @MainActor in
            if nsError.code == NSURLErrorCancelled && resume == nil { return }
            if let resume { self.resumeData["\(key.package)|\(key.file)"] = resume }
            let offline = nsError.code == NSURLErrorNotConnectedToInternet || nsError.code == NSURLErrorDataNotAllowed
            self.states[key.package] = .failed(offline ? "No connection. Check your internet (or allow mobile data) and try again." : "The download stopped. Tap to try again.")
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}

/// Lets the system wake the app to finish a download that completed while it was in the background.
#if canImport(UIKit)
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            if identifier == PackStore.sessionID { self.handlePackSessionEvents(completionHandler) }
            else { OfflineModelStore.shared.setBackgroundCompletion(completionHandler) }
        }
    }
}
#else
/// macOS keeps the app running (or relaunches it) for background downloads, so there is nothing to hand back.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static var explicitQuit = false

    static func quitCompletely() {
        explicitQuit = true
        NSApp.terminate(nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            guard let w = note.object as? NSWindow, w.canBecomeMain else { return }
            self?.syncDockVisibility()
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            guard let w = note.object as? NSWindow, w.canBecomeMain else { return }
            DispatchQueue.main.async { self?.syncDockVisibility(closing: w) }
        }
    }

    private func syncDockVisibility(closing: NSWindow? = nil) {
        let hasMain = NSApp.windows.contains { $0 !== closing && $0.canBecomeMain && $0.isVisible }
        let target: NSApplication.ActivationPolicy = hasMain ? .regular : .accessory
        if NSApp.activationPolicy() != target {
            NSApp.setActivationPolicy(target)
        }
    }

    /// Nativity stays in the menu bar when its window is closed or when quit from the Dock/Cmd+Q (Granola-style).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.explicitQuit { return .terminateNow }
        for w in sender.windows where w.canBecomeMain && w.isVisible {
            w.orderOut(nil)
        }
        if sender.activationPolicy() != .accessory {
            sender.setActivationPolicy(.accessory)
        }
        return .terminateCancel
    }
}
#endif

extension OfflineModelStore {
    func setBackgroundCompletion(_ handler: @escaping () -> Void) { backgroundCompletion = handler }
}
