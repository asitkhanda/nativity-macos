import AppKit
import AVFoundation
import SwiftUI

/// Dictate anywhere: hold a key, speak, let go, and the words are typed into whatever app you are in.
///
/// It owns its own `Transcriber`.
@MainActor @Observable
final class DictationController {
    static let shared = DictationController()

    enum Phase: Equatable {
        case idle
        case starting
        case listening(locked: Bool)
        case finishing
        case done(String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var history: [DictationRecord] = []
    /// Whether the key is being watched. False until the permissions are in place.
    private(set) var hotkeyActive = false
    /// Set while onboarding teaches the key, so it works before setup is finished.
    var preview = false { didSet { reconfigure() } }
    /// The app the words are going into, by name.
    private(set) var targetName: String?
    /// The recording in progress (or about to be). When one is let go it is handed to a background job to be read and typed, and a
    /// fresh one takes its place, so the key can start the next dictation without waiting for the last to be read.
    private(set) var transcriber: Transcriber = DictationController.makeTranscriber()
    private static func makeTranscriber() -> Transcriber {
        let t = Transcriber()
        t.forDictation = true
        return t
    }
    /// Bumped by every new recording, so a job that was still finishing an earlier one knows the pill is no longer its to change.
    @ObservationIgnored private var generation = 0
    /// The latest finishing job. The next one waits for it before typing, so dictations are typed in the order they were spoken.
    @ObservationIgnored private var typingChain: Task<Void, Never>?

    @ObservationIgnored private var settings: AppSettings?
    @ObservationIgnored private let hotkey = HotkeyMonitor()
    @ObservationIgnored private var pressedAt: TimeInterval = -1e9
    @ObservationIgnored private var releasedAt: TimeInterval = -1e9
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var wantStop = false
    @ObservationIgnored private var ignoreNextUp = false
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var resetTask: Task<Void, Never>?
    @ObservationIgnored private var target: NSRunningApplication?
    @ObservationIgnored private var panel: FloatingPanel<DictationPill>?
    @ObservationIgnored private var retry: Timer?
    @ObservationIgnored private var registered = false

    var isBusy: Bool { phase != .idle }
    var hotkeyRunning: Bool { hotkey.isRunning }

    // MARK: Setup

    func attach(settings: AppSettings) {
        self.settings = settings
        if history.isEmpty { history = Self.load() }
        DictationContext.shared.seedFromHistoryIfNeeded(history, enabled: settings.experimental.usesSmartCleanup)
        if panel == nil {
            panel = FloatingPanel(size: DictationPill.panelSize(liveText: settings.dictation.liveText), anchor: .bottomCenter(inset: 8), clickThrough: true,
                                  content: DictationPill(controller: self, settings: settings))
            // Build the pill's views and shaders now, while nobody is waiting, so the first press does not stall.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.panel?.prewarm() }
        }
        _ = Self.tink; _ = Self.pop
        SystemVolume.shared.restorePending()
        hotkey.onDown = { [weak self] in self?.triggerDown() }
        hotkey.onUp = { [weak self] in self?.triggerUp() }
        hotkey.onEscape = { [weak self] in self?.cancel() }
        hotkey.onChord = { [weak self] in self?.chord() }
        // Permissions are granted in System Settings, away from the app; keep trying until the key can be watched.
        scheduleRetry(every: 1.5)
        reconfigure()
    }

    /// Starts or stops watching the key to match the settings and the permissions. Called whenever either changes.
    func reconfigure() {
        guard let settings else { return }
        let d = settings.dictation
        hotkey.shortcut = d.shortcut
        hotkey.trigger = d.trigger
        #if DEBUG
        // `NV_TRIGGER=rightOption` tries the key with synthetic key events, which fn cannot be given.
        if let raw = ProcessInfo.processInfo.environment["NV_TRIGGER"], let t = DictationTrigger(rawValue: raw) { hotkey.trigger = t }
        #endif
        #if DEBUG
        // A benchmark run, or a copy started with `-nokey` for screenshots, is a second copy of the app: it must never answer the key, or every dictation would be typed twice.
        if SttBench.isRunning || CommandLine.arguments.contains("-nokey") { if hotkey.isRunning { hotkey.stop() }; return }
        #endif
        if d.enabled, settings.data.onboarded || preview {
            if !hotkey.isRunning, !hotkey.start(), !registered { registered = true; HotkeyMonitor.register() }
        } else if hotkey.isRunning {
            hotkey.stop()
        }
        if hotkeyActive != hotkey.isRunning { hotkeyActive = hotkey.isRunning }
        // Once the key is being watched there is little to wait for, so check far less often and let the Mac idle.
        scheduleRetry(every: hotkey.isRunning ? 20 : 1.5)
        warmModel()
    }

    @ObservationIgnored private var retryEvery = 0.0
    private func scheduleRetry(every seconds: Double) {
        guard seconds != retryEvery else { return }
        retryEvery = seconds
        retry?.invalidate()
        retry = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reconfigure() }
        }
    }

    /// Loads the dictation model ahead of the first dictation, so the key never waits for it. Done again when the language or model
    /// changes. Without it the first press of the day loads the model first, and "listening" shows late.
    @ObservationIgnored private var warmedKey: String?
    private func warmModel() {
        guard let settings, settings.dictation.enabled, hotkey.isRunning else { return }
        if settings.dictation.polish { DictationPolish.prepare(for: settings.data.language) }
        guard settings.data.provider == .offline else { return }
        if AppleSpeech26.needsRefresh { AppleSpeech26.refresh() }
        let language = settings.data.language
        if language == "en", settings.usesAppleEnglish {
            // Apple's model is the one in use: nothing of ours to load, but its language must be on this Mac before the first dictation.
            guard warmedKey != "en-apple" else { return }
            warmedKey = "en-apple"
            if #available(macOS 26.0, *) { Task { await AppleSpeech.prepareEnglish() } }
            return
        }
        if language == "en" {
            guard warmedKey != "en", let package = OfflineCatalog.shared.package(.english, language: "en"), OfflineModelStore.shared.isInstalled(package) else { return }
            warmedKey = "en"
            EnglishEngine.shared.preload(package: package, directory: OfflineModelStore.shared.directory(package))
            return
        }
        guard let package = settings.offlinePackage, OfflineModelStore.shared.isInstalled(package) else { return }
        let key = "\(language)/\(package.id)"
        guard warmedKey != key else { return }
        warmedKey = key
        let directory = OfflineModelStore.shared.directory(package)
        if package.tier == .lite { LiteEngine.shared.preload(package: package, directory: directory) }
        else { OfflineEngine.shared.preload(package: package, language: language, directory: directory) }
    }

    // MARK: The key


    /// Loaded once, so the first press does not wait for the sound file.
    private static let tink = NSSound(named: "Tink")
    private static let pop = NSSound(named: "Pop")
    private static func play(_ sound: NSSound?) { DispatchQueue.global(qos: .userInitiated).async { sound?.stop(); sound?.play() } }

    /// True while the person is recording a new shortcut, so pressing keys then does not start a dictation.
    @ObservationIgnored var recordingShortcut = false

    private func triggerDown() {
        guard let settings, settings.dictation.enabled, !recordingShortcut else { return }
        switch phase {
        case .idle, .finishing, .done, .failed:
            // Also while the last dictation is still being read or shown: the next one starts at once.
            pressedAt = hotkey.eventTime
            begin(locked: settings.dictation.mode == .toggle)
        case .listening(locked: true):
            ignoreNextUp = true
            finish()
        case .starting, .listening(locked: false):
            if tapPending, hotkey.eventTime - releasedAt <= Self.doubleTapSeconds + 0.1 {
                // A second tap straight after a quick one: hands-free, until the key is pressed again (or the close button).
                tapPending = false
                tapWindow?.cancel()
                ignoreNextUp = true
                if phase == .starting { ignoreNextLockTap = true } else { set(.listening(locked: true)) }
            } else if phase == .starting {
                // Pressed again before it had started: that is a tap to cancel.
                cancel()
            }
        default: break
        }
    }

    private func triggerUp() {
        if ignoreNextUp { ignoreNextUp = false; return }
        guard let settings, settings.dictation.mode == .hold else { return }
        switch phase {
        case .starting, .listening(locked: false):
            releasedAt = hotkey.eventTime
            if hotkey.eventTime - pressedAt < Self.tapSeconds {
                // A quick tap. It only means something if a second one follows at once; otherwise it was an accident, and
                // the recording is thrown away without typing anything.
                tapPending = true
                tapWindow?.cancel()
                tapWindow = Task { @MainActor [weak self] in
                    // Longer than the gap itself: the app may be busy when the second press arrives, and that press is judged by its own time.
                    try? await Task.sleep(for: .seconds(Self.doubleTapSeconds + 0.35))
                    guard !Task.isCancelled, let self, self.tapPending else { return }
                    self.tapPending = false
                    self.cancel()
                }
            } else {
                requestFinish()
            }
        default: break
        }
    }
    /// A press shorter than this is a tap, not a hold.
    private static let tapSeconds = 0.35
    /// A second tap must start within this long of the first one's release.
    private static let doubleTapSeconds = 0.3
    @ObservationIgnored private var tapPending = false
    @ObservationIgnored private var tapWindow: Task<Void, Never>?
    @ObservationIgnored private var ignoreNextLockTap = false

    private func chord() {
        // The key was only part of a shortcut such as Command-C, so throw the dictation away.
        if hotkey.eventTime - pressedAt < 0.5, phase != .idle { cancel() }
    }

    // MARK: Running

    private func set(_ new: Phase) {
        phase = new
        // Only hands-free has a button to press, so only then does the pill take clicks.
        var locked = false
        if case .listening(true) = new { locked = true }
        panel?.configure(size: DictationPill.panelSize(liveText: settings?.dictation.liveText ?? false), interactive: locked)
        switch new {
        case .idle:
            panel?.hide(after: 0.25)
            // Whatever ended it, the microphone must be closed shortly after the pill goes.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard let self, self.phase == .idle else { return }
                self.transcriber.releaseMicrophone()
            }
        default:
            if settings?.dictation.showPill ?? true { panel?.show() }
        }
        // The Mac's sound goes quiet while dictating, so a video or music does not talk over it, and returns as soon as the
        // microphone has closed, not when the pill finally goes.
        switch new {
        case .starting, .listening:
            if settings?.dictation.lowerVolume ?? true { SystemVolume.shared.duck(after: settings?.dictation.sounds == true ? 0.18 : 0) }
        default:
            SystemVolume.shared.restore()
        }
        NotificationCenter.default.post(name: .nvDictationPhase, object: nil)
    }

    #if DEBUG
    /// Shows the pill in a state, for checking how it looks.
    func debugShow(_ phase: Phase) { set(phase) }
    #endif

    func start(locked: Bool = true) {
        switch phase {
        case .idle, .finishing, .done, .failed: break
        default: return
        }
        pressedAt = -1e9
        Diagnostics.log("dictation start (menu or shortcut, locked \(locked))")
        begin(locked: locked)
    }

    func stopFromMenu() { if case .listening = phase { finish() } }

    private func begin(locked: Bool) {
        guard let settings else { return }
        resetTask?.cancel()
        generation += 1
        target = NSWorkspace.shared.frontmostApplication
        targetName = target?.localizedName
        wantStop = false
        ignoreNextLockTap = false
        startedAt = Date()
        set(.starting)
        if settings.dictation.sounds { Self.play(Self.tink) }
        if settings.dictation.polish { DictationPolish.prepare(for: settings.data.language) }
        transcriber.clear()
        run = Task { @MainActor in
            let result = await transcriber.start(settings)
            // Cancelled while starting (a tap that was let go at once, or the close button): the microphone may have just opened.
            if Task.isCancelled || phase == .idle {
                if transcriber.isActive { await transcriber.stop() }
                transcriber.clear()
                transcriber.releaseMicrophone()
                return
            }
            switch result {
            case .ok:
                // Stay on "starting" until the microphone is really delivering sound (and the model is ready), so the pill never says
                // "listening" while the first words would still be lost. Don't wait forever.
                var waited = 0.0
                while transcriber.status != .listening, transcriber.status != .idle, waited < 3, !Task.isCancelled, !wantStop {
                    try? await Task.sleep(for: .milliseconds(20)); waited += 0.02
                }
                if Task.isCancelled { return }
                if wantStop { finish(); return }
                if ignoreNextLockTap { ignoreNextLockTap = false; set(.listening(locked: true)) }
                else { set(.listening(locked: locked)) }
            case .noMic: fail("Allow the microphone in System Settings.")
            case .noKey: fail(transcriber.error ?? "Nativity is not ready for this language yet.")
            }
        }
    }

    /// The key came up. If the recording is still starting, finish as soon as it has.
    private func requestFinish() {
        if phase == .starting { wantStop = true } else { finish() }
    }

    func cancel() {
        guard phase != .idle else { return }
        run?.cancel()
        wantStop = false
        tapPending = false
        tapWindow?.cancel()
        Task { @MainActor in
            if transcriber.isActive { await transcriber.stop() }
            transcriber.clear()
            set(.idle)
        }
    }

    private func finish() {
        guard let settings, phase != .finishing else { return }
        set(.finishing)
        let seconds = Date().timeIntervalSince(startedAt)
        // This recording goes to its own job; the next one gets a fresh transcriber and can start straight away.
        let t = transcriber
        transcriber = Self.makeTranscriber()
        let mine = generation
        let target = self.target
        let targetName = self.targetName
        let previous = typingChain
        let job = Task { @MainActor in
            #if DEBUG
            let timing0 = Date()
            #endif
            await t.stop()
            // The speech model closes by itself once it has said the last words; don't wait forever.
            var waited = 0.0
            // The offline models read the whole recording once the key is let go, so a long one takes longer than the online services.
            let limit = settings.data.provider == .offline ? 60.0 : 12.0
            while t.status != .idle, waited < limit { try? await Task.sleep(for: .milliseconds(10)); waited += 0.01 }
            let raw = t.text
            let error = t.error
            #if DEBUG
            let timingStt = Date().timeIntervalSince(timing0)
            #endif
            t.clear()
            t.releaseMicrophone()
            // Typed in the order spoken: wait for an earlier dictation that is still being typed.
            await previous?.value
            // Escape while it was being read: nothing is typed.
            if Task.isCancelled { if self.generation == mine { set(.idle) }; return }
            let current = { self.generation == mine }
            let d = settings.dictation
            let lang = settings.data.language
            var text = d.tidy ? DictationCleanup.tidy(raw, language: lang, dictionary: d.dictionary)
                              : raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                if current() { fail(error ?? "Didn't catch anything.") }
                return
            }
            #if DEBUG
            let timingPolish0 = Date()
            #endif
            if d.polish {
                var context: DictationPolish.Context?
                if settings.experimental.usesSmartCleanup {
                    let mine = d.dictionary.map(\.write).filter { !$0.isEmpty }
                    context = .init(app: targetName, terms: Array((mine + DictationContext.shared.hints(limit: 40) + DictationPolish.Context.tech).prefix(70)))
                }
                text = await DictationPolish.polish(text, language: lang, context: context)
            }
            // Experimental: the way people text, in English letters ("main kal office jaunga"). Words already in English letters stay.
            if settings.experimental.typesInEnglishLetters, IndicRoman.supports(lang) { text = IndicRoman.convert(text, language: lang) }
            if d.trailingSpace, !text.hasSuffix("\n") { text += " " }
            // Make sure the app the person was in is still in front before typing into it. (If they have already started the next
            // dictation somewhere else, the words still go where they were spoken.)
            if let target, target != NSWorkspace.shared.frontmostApplication, !target.isTerminated {
                target.activate()
                try? await Task.sleep(for: .milliseconds(120))
            }
            #if DEBUG
            // `NV_NO_INSERT=1` (with `-dictate`) keeps the text out of the front app and writes it to the file named by NV_RESULT_FILE.
            if ProcessInfo.processInfo.environment["NV_NO_INSERT"] != nil {
                print(String(format: "NVTIMING\tstt_ms=%.0f\tpolish_ms=%.0f\ttotal_ms=%.0f\traw=%@", timingStt * 1000, Date().timeIntervalSince(timingPolish0) * 1000, Date().timeIntervalSince(timing0) * 1000, raw))
                if let file = ProcessInfo.processInfo.environment["NV_RESULT_FILE"] { try? text.write(toFile: file, atomically: true, encoding: .utf8) }
                if d.sounds { Self.play(Self.pop) }
                if current() { set(.done("Typed")); scheduleReset(after: 0.9) }
                return
            }
            #endif
            let outcome = await TextInserter.insert(text, restoreClipboard: d.restoreClipboard, pressReturn: d.pressReturn)
            switch outcome {
            case .typed:
                Diagnostics.log("dictation typed into \(targetName ?? "an app"): \(text.count) characters in \(String(format: "%.1f", seconds)) s, language \(lang)")
                record(text.trimmingCharacters(in: .whitespacesAndNewlines), language: lang, seconds: seconds, app: targetName)
                if settings.experimental.usesSmartCleanup, lang == "en" { DictationContext.shared.learn(from: text, app: targetName) }
                if d.sounds { Self.play(Self.pop) }
                if current() { set(.done("Typed")) }
            case .copied(let why):
                record(text.trimmingCharacters(in: .whitespacesAndNewlines), language: lang, seconds: seconds, app: targetName)
                if current() { set(.done(why)) }
            case .refused(let why):
                Diagnostics.log("dictation could not type: \(why)")
                if current() { set(.failed(why)) }
            }
            if current() { scheduleReset(after: outcome == .typed ? 0.9 : 2.8) }
        }
        run = job
        typingChain = job
    }

    private func fail(_ message: String) {
        Diagnostics.log("dictation failed: \(message)")
        transcriber.clear()
        set(.failed(message))
        scheduleReset(after: 2.8)
    }

    private func scheduleReset(after seconds: Double) {
        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, !transcriber.isActive { set(.idle) }
        }
    }

    // MARK: History

    private func record(_ text: String, language: String, seconds: Double, app: String?) {
        guard let settings, settings.dictation.keepHistory, !text.isEmpty else { return }
        let words = text.split { $0.isWhitespace }.count
        history.insert(DictationRecord(text: text, language: language, app: app, seconds: seconds, words: words), at: 0)
        if history.count > 300 { history.removeLast(history.count - 300) }
        Self.save(history)
    }

    func clearHistory() { history = []; Self.save([]) }
    func remove(_ id: UUID) { history.removeAll { $0.id == id }; Self.save(history) }

    var wordsToday: Int { history.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.words } }
    var wordsTotal: Int { history.reduce(0) { $0 + $1.words } }

    private static var historyURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Nativity", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dictation-history.json")
    }
    private static func load() -> [DictationRecord] {
        (try? JSONDecoder().decode([DictationRecord].self, from: Data(contentsOf: historyURL))) ?? []
    }
    private static func save(_ records: [DictationRecord]) {
        var url = historyURL
        try? JSONEncoder().encode(records).write(to: url, options: .atomic)
        // What was dictated can be private: readable by this account only, and kept out of Time Machine and other backups.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

extension Notification.Name {
    static let nvDictationPhase = Notification.Name("nativity.dictationPhase")
    static let nvClosePages = Notification.Name("nativity.closePages")
    static let nvOpenDictation = Notification.Name("nativity.openDictation")
}

/// Learns once which languages Apple's speech model reads on this Mac (macOS 26 and later).
@MainActor
enum AppleSpeech26 {
    private(set) static var needsRefresh = true
    static func refresh() {
        needsRefresh = false
        if #available(macOS 26.0, *) { Task { await AppleSpeech.refreshLanguages() } }
    }
}
