import Foundation

/// Offline transcription behind the same interface as the online services, shown while the person is still talking.
///
/// The offline models read a stretch of audio at a time, so streaming is done by reading the most recent audio again and again:
///
/// * Everything since the last finished word is kept in a buffer, with a second of earlier audio for context.
/// * Every few tenths of a second that buffer is read. Words well inside it are settled and added to the text for good; the
///   last few are shown as tentative text, which the next reading may change.
/// * A word settles once enough audio has followed it. A pause settles everything, and the buffer starts again.
/// * How often it reads follows how long a reading takes on this phone, so a slower phone falls back to reading less often
///   instead of falling behind.
///
/// Audio that arrives before the model has loaded waits in the buffer, so no words are lost.
final class OfflineSession: SttSession {
    private let handlers: SttHandlers
    private let package: OfflinePackage
    private let language: String
    private var decoder: SpeechDecoder?
    private var closed = false
    private var finishing = false
    private var busy = false

    private static let rate = 16000
    /// How much earlier audio is read along with the new. The models need a run-up to read well: about four seconds is close to
    /// reading the whole thing at once. On a phone that is slow to read, a shorter run-up trades some accuracy for speed.
    private var leftContext: Double {
        #if DEBUG
        if let fixed = OfflineSession.fixedContext { return fixed }
        #endif
        return lastInference < 0.7 ? 4.0 : (lastInference < 1.2 ? 3.2 : 2.6)
    }
    #if DEBUG
    private static let fixedContext: Double? = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "-lctx"), i + 1 < a.count { return Double(a[i + 1]) }
        return nil
    }()
    private static func arg(_ flag: String, _ fallback: Double) -> Double {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: flag), i + 1 < a.count, let v = Double(a[i + 1]) { return v }
        return fallback
    }
    private let lookahead = OfflineSession.arg("-look", 0.7)
    #else
    private let lookahead = 0.7         // a word settles once this much audio has followed it
    #endif
    private let maxWindow = 10.0        // never read more than this much at once
    private let pauseChunks = 6         // 0.6 s of quiet ends a phrase
    private let minNew = 0.25           // seconds of new audio before reading again

    // Audio: `audio[0]` is the sample numbered `base`. Sample numbers count from the start of the session.
    private var audio: [Float] = []
    private var base = 0
    private var total = 0
    private var anchor = 0              // where the audio that is not yet settled begins
    private var lastRunEnd = 0
    private var lastRunStart = Date.distantPast

    // Speech detection, to know when someone is talking.
    private var gate = VoiceGate()
    private var inSpeech = false
    private var quiet = 0
    private var onset: Date?
    private var gotFirstText = false

    private var lastInference = 0.3
    /// Readings in a row that failed, and whether the person has been told. One failure is a lost phrase; three is a problem.
    private var failures = 0
    private var reportedFailure = false
    private var busySince: Date?
    private var reportedStall = false
    #if DEBUG
    private var everything: [Float] = []
    #endif
    private var tentative = ""
    private var lastSettled: (text: String, end: Double)?
    /// The words of the previous reading, to see which ones a second reading agrees on.
    private var previousRead: [TimedWord] = []

    /// Finishing may need a few readings of what is left, so the session is allowed longer than the online ones.
    var finishGrace: TimeInterval { 45 }
    var isReady: Bool { decoder != nil && !closed }

    init(package: OfflinePackage, language: String, directory: URL, handlers: SttHandlers) {
        self.package = package
        self.language = language
        self.handlers = handlers
        OfflineEngine.shared.load(package: package, language: language, directory: directory) { [weak self] result in
            DispatchQueue.main.async { self?.loaded(result) }
        }
    }

    private func loaded(_ result: Result<SpeechDecoder, Error>) {
        guard !closed else { return }
        switch result {
        case .success(let d):
            decoder = d
            handlers.onStarted()
            pump()
        case .failure(let error):
            handlers.onError((error as? LocalizedError)?.errorDescription ?? "The offline model could not start.")
            closeNow()
        }
    }

    // MARK: Audio in

    func sendAudio(_ pcm: Data) {
        guard !closed, !finishing else { return }
        let floats: [Float] = pcm.withUnsafeBytes { raw in raw.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        guard !floats.isEmpty else { return }
        audio.append(contentsOf: floats)
        #if DEBUG
        everything.append(contentsOf: floats)
        #endif
        total += floats.count
        checkStall()
        detectSpeech(floats)
        trim()
        pump()
    }

    /// A reading that has not come back for half a minute means the model is stuck or far too slow; say so instead of staying silent.
    private func checkStall() {
        guard busy, !reportedStall, let since = busySince, Date().timeIntervalSince(since) > 30 else { return }
        reportedStall = true
        handlers.onError("The offline model has stopped answering. Stop and start again; if it keeps happening, try a smaller model in Settings.")
        record("stalled: a reading has taken more than 30 s", headline: "model stalled")
    }

    func finish() {
        guard !closed else { return }
        #if DEBUG
        // A reference: the same audio read in one go, to tell the model's own mistakes from streaming ones.
        if !finishing, let d = decoder, everything.count > 8000 {
            let all = everything, lang = language
            OfflineEngine.shared.queue.async { let text = (try? d.transcribe(all, language: lang)) ?? "(failed)"; NSLog("[oneshot] %@", text); Diagnostics.log("one-shot read: \(text.count) characters") }
        }
        #endif
        finishing = true
        pump()
    }

    func close() { closeNow() }

    /// A simple loudness check: it learns how quiet the room is, treats clearly louder audio as speech, and calls a pause after
    /// a short stretch of quiet.
    private func detectSpeech(_ chunk: [Float]) {
        let level = VoiceGate.rms(chunk)
        let startLevel = gate.startLevel
        let keepLevel = gate.keepLevel
        gate.update(level: level, inSpeech: inSpeech)
        if !inSpeech {
            if level >= startLevel {
                inSpeech = true
                quiet = 0
                onset = Date()
                gotFirstText = false
                // Speech began a moment before it was noticed.
                anchor = max(anchor, total - chunk.count - Int(0.3 * Double(Self.rate)))
            } else {
                // Nothing yet: keep the start of the unsettled audio close behind, so silence is never read.
                anchor = max(anchor, total - Int(0.3 * Double(Self.rate)))
            }
        } else if level >= keepLevel {
            quiet = 0
        } else {
            quiet += 1
        }
    }

    /// Drops audio that is older than the context needed.
    private func trim() {
        let keepFrom = max(0, anchor - Int(leftContext * Double(Self.rate)))
        if keepFrom > base {
            audio.removeFirst(keepFrom - base)
            base = keepFrom
        }
    }

    // MARK: Reading

    /// Starts the next reading if one is due.
    private func pump() {
        guard !closed, let decoder, !busy else { return }
        let pause = inSpeech && quiet >= pauseChunks
        let unsettled = total - anchor
        let enoughNew = Double(total - lastRunEnd) / Double(Self.rate) >= max(minNew, lastInference * 1.1)
        let hasSomething = inSpeech || !tentative.isEmpty

        if finishing {
            if hasSomething && unsettled > Self.rate / 5 { run(decoder, final: true); return }
            // Nothing left to read.
            if !tentative.isEmpty { handlers.onDelta(tentative + "\n"); tentative = ""; handlers.onPartial("") }
            closeNow()
            return
        }
        if pause { run(decoder, final: true); return }
        if inSpeech && enoughNew && unsettled > Self.rate / 5 { run(decoder, final: false) }
    }

    private func run(_ decoder: SpeechDecoder, final: Bool) {
        busy = true
        busySince = Date()
        let windowStart = max(base, anchor - Int(leftContext * Double(Self.rate)))
        // Catching up after a long wait, the audio is read in order, a piece at a time.
        let cap = windowStart + Int((maxWindow + leftContext) * Double(Self.rate))
        let windowEnd = min(total, cap)
        let catchingUp = windowEnd < total
        let samples = Array(audio[(windowStart - base)..<(windowEnd - base)])
        let started = Date()
        let hop = started.timeIntervalSince(lastRunStart)
        lastRunStart = started
        lastRunEnd = windowEnd
        let language = self.language
        let endIsNow = !catchingUp

        OfflineEngine.shared.queue.async { [weak self] in
            var words: [TimedWord] = []
            var failure: Error?
            // A window with no speech in it is not read: these models write made-up words for tones, thumps and clatter.
            if SpeechCheck.shared.hasSpeech(samples) {
                do { words = try decoder.words(samples, language: language) } catch { failure = error }
            }
            let took = Date().timeIntervalSince(started)
            DispatchQueue.main.async {
                self?.apply(words, failure: failure, windowStart: windowStart, windowEnd: windowEnd, final: final && !catchingUp, force: catchingUp,
                            took: took, hop: hop, started: started, endIsNow: endIsNow)
            }
        }
    }

    private func apply(_ words: [TimedWord], failure: Error?, windowStart: Int, windowEnd: Int, final: Bool, force: Bool,
                       took: Double, hop: Double, started: Date, endIsNow: Bool) {
        busy = false
        busySince = nil
        guard !closed else { return }
        noteReading(failure)
        lastInference = took
        let rate = Double(Self.rate)
        let origin = Double(windowStart) / rate
        let anchorTime = Double(anchor) / rate
        // Words whose middle lies before the unsettled audio were settled by an earlier reading.
        var fresh = words.map { TimedWord(text: $0.text, start: $0.start + origin, end: $0.end + origin) }
            .filter { ($0.start + $0.end) / 2 >= anchorTime }
        // The last settled word is often read again at the start of the next window; it must not appear twice.
        // The same word may come back split differently ("उठकर" then "उठ" "कर"), so up to three words are joined to compare.
        if let last = lastSettled {
            let lastText = last.text.replacingOccurrences(of: " ", with: "")
            while let first = fresh.first, first.start < last.end + 0.25 {
                var drop = 0
                for k in 1...min(3, fresh.count) {
                    let joined = fresh[0..<k].map(\.text).joined()
                    if joined == lastText || (joined.count >= 2 && lastText.count >= 2 && (lastText.hasPrefix(joined) || joined.hasPrefix(lastText))) { drop = k }
                }
                if drop == 0 { break }
                fresh.removeFirst(drop)
            }
        }
        let cutoff = final ? Double.infinity : Double(windowEnd) / rate - (force ? 0.4 : lookahead)
        // A word settles only when two readings in a row give it at about the same time. A word that has had a long wait settles
        // anyway, so one that keeps changing cannot hold up the text, and a pause or a forced piece settles everything.
        let old = Double(windowEnd) / rate - 2.0
        func agreed(_ w: TimedWord) -> Bool {
            final || force || w.end <= old || previousRead.contains { $0.text == w.text && abs($0.start - w.start) <= 0.3 }
        }
        var settledCount = 0
        while settledCount < fresh.count, fresh[settledCount].end <= cutoff, agreed(fresh[settledCount]) { settledCount += 1 }
        previousRead = fresh
        let settled = fresh[..<settledCount]
        let rest = Array(fresh[settledCount...])

        if let last = settled.last { lastSettled = (last.text, last.end) }
        if !settled.isEmpty {
            handlers.onDelta(settled.map(\.text).joined(separator: " ") + (final && rest.isEmpty ? "\n" : " "))
        } else if final && fresh.isEmpty && !tentative.isEmpty {
            handlers.onDelta(tentative + "\n")
        }
        if final {
            anchor = windowEnd
            inSpeech = false
            quiet = 0
            tentative = ""
        } else if let first = rest.first {
            // Move to the first tentative word, but only if nothing was skipped on the way: a gap with no words in it may be speech
            // the model failed to read, and that audio is kept to be read again with more around it.
            let from = settled.last?.end ?? anchorTime
            anchor = max(anchor, Int((first.start - from <= 0.6 ? first.start : from) * rate))
            tentative = rest.map(\.text).joined(separator: " ")
        } else if let last = settled.last {
            anchor = max(anchor, Int(last.end * rate))
            tentative = ""
        } else if force {
            // A piece that held no words still has to be passed over, or the same piece would be read again forever.
            anchor = max(anchor, windowEnd)
            tentative = ""
        }
        // A reading that found nothing new leaves what was shown as it was.
        if !words.isEmpty || final { handlers.onPartial(final ? "" : tentative) }
        trim()

        if !gotFirstText, let onset, !fresh.isEmpty {
            gotFirstText = true
            record(String(format: "first words %.2fs after speech began", Date().timeIntervalSince(onset)), headline: nil)
        }
        #if DEBUG
        NSLog("[stream] %@ win=%.1f-%.1f settled=\"%@\" tentative=\"%@\" took=%.2f", final ? "PAUSE" : "read ", Double(windowStart) / rate, Double(windowEnd) / rate, settled.map(\.text).joined(separator: " "), tentative, took)
        #endif
        let lag = endIsNow ? Date().timeIntervalSince(started) : nil
        let window = Double(windowEnd - windowStart) / rate
        let line = String(format: "read %.2fs of audio in %.2fs (%.2fx) · every %.2fs · text shown %.2fs after the audio%@",
                          window, took, took / max(window, 0.01), hop == .infinity || hop > 30 ? 0 : hop, lag ?? 0, final ? " · pause" : "")
        record(line, headline: String(format: "read %.1fs in %.2fs · every %.2fs · delay ~%.2fs", window, took, min(hop, 99), lag ?? 0))

        pump()
    }

    /// A failed reading used to look the same as silence. Now it is counted, written to the diagnostics, and after three in a row
    /// the person is told, once, so a dead model is never mistaken for a quiet room.
    private func noteReading(_ failure: Error?) {
        guard let failure else {
            failures = 0
            if reportedStall { reportedStall = false }
            return
        }
        failures += 1
        record("reading failed (\(failures) in a row): \(failure.localizedDescription)", headline: "reading failed")
        if failures >= 3, !reportedFailure {
            reportedFailure = true
            handlers.onError("The offline model is having trouble reading the audio, so some speech may be missing. Stop and start again if it continues.")
        }
    }

    private func record(_ line: String, headline: String?) {
        Task { @MainActor in Diagnostics.shared.record(line, headline: headline) }
    }

    private func closeNow() {
        guard !closed else { return }
        closed = true
        handlers.onClose()
    }
}
