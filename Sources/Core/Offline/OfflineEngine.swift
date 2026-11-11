import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Keeps the offline model loaded between phrases, and loads it off the main thread.
///
/// Loading takes a few seconds and the model is large, so it is kept for the length of a session, then released when the app
/// goes to the background or the system asks for memory back.
final class OfflineEngine: @unchecked Sendable {
    static let shared = OfflineEngine()

    /// All model work happens on this one queue, so phrases are read in order and the model is never used from two places at once.
    let queue = DispatchQueue(label: "space.asit.nativity.offline", qos: .userInitiated)
    private var decoder: SpeechDecoder?
    private var loadedKey: String?
    private var frontend: MelFrontend?
    private var observers: [NSObjectProtocol] = []
    private var pressure: DispatchSourceMemoryPressure?

    private init() {
        #if canImport(UIKit)
        // A phone has two fast cores; more threads than that tend to land on the slow ones.
        let note = NotificationCenter.default
        observers.append(note.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in self?.unload() })
        // A model that stays resident in the background is the first thing the system ends an app for, so it is released there.
        observers.append(note.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in self?.unload() })
        #else
        // A Mac has memory to spare while the app is open; the model is released only when the system is short of memory.
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in self?.unload() }
        source.resume()
        pressure = source
        #endif
    }

    private func melFrontend() throws -> MelFrontend {
        if let f = frontend { return f }
        guard let url = Bundle.main.url(forResource: "mel80", withExtension: "bin"), let blob = try? Data(contentsOf: url), let f = MelFrontend(blob: blob) else {
            throw OfflineError.missingFile("mel80.bin")
        }
        frontend = f
        return f
    }

    /// Loads (or reuses) the decoder for a package. Calls `done` on the engine queue.
    func load(package: OfflinePackage, language: String, directory: URL, done: @escaping (Result<SpeechDecoder, Error>) -> Void) {
        queue.async {
            let key = package.id
            if let d = self.decoder, self.loadedKey == key { done(.success(d)); return }
            self.decoder = nil; self.loadedKey = nil
            do {
                #if canImport(UIKit)
                let threads = max(2, min(3, ProcessInfo.processInfo.activeProcessorCount))
                #else
                let threads = max(4, min(8, ProcessInfo.processInfo.activeProcessorCount))
                #endif
                let d: SpeechDecoder
                switch package.tier {
                case .vaani: d = try VaaniDecoder(directory: directory, threads: threads)
                case .accurate: d = try AccurateDecoder(directory: directory, frontend: try self.melFrontend(), threads: threads)
                default: d = try QuickDecoder(directory: directory, language: language, frontend: try self.melFrontend(), threads: threads)
                }
                self.decoder = d; self.loadedKey = key
                done(.success(d))
            } catch {
                done(.failure(error))
            }
        }
    }

    /// Loads the model ahead of time, so the first tap on the mic does not wait for it.
    func preload(package: OfflinePackage, language: String, directory: URL) {
        load(package: package, language: language, directory: directory) { _ in }
    }

    func unload() {
        queue.async { self.decoder = nil; self.loadedKey = nil }
    }
}
