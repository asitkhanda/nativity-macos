import AVFoundation

/// Captures the microphone as 16 kHz mono 16-bit PCM in 100 ms chunks, with a loudness reading for each.
final class AudioCapture {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var pending = Data()
    private let chunkBytes = sampleRate / 10 * 2
    /// Called on the main queue.
    var onChunk: ((Data, Double) -> Void)?
    /// A reading of the voice about every 40 ms: loudness (0 to 1) and pitch in Hz, nil when the sound has no clear pitch.
    /// Called on the main queue.
    var onVoice: ((Double, Double?) -> Void)?
    private var recent = [Float](repeating: 0, count: PitchDetector.window)

    func start() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        #endif

        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: inFormat, to: outFormat) else { throw NSError(domain: "Audio", code: 1) }
        let ratio = Double(sampleRate) / inFormat.sampleRate

        input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
            var fed = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, out.frameLength > 0, let samples = out.int16ChannelData?[0] else { return }
            self.append(Data(bytes: samples, count: Int(out.frameLength) * 2))
            self.listen(samples, count: Int(out.frameLength))
        }
        engine.prepare()
        try engine.start()
    }

    /// Reads loudness and pitch from the newest audio, on the audio thread, and hands the result to the main queue.
    private func listen(_ samples: UnsafePointer<Int16>, count: Int) {
        guard count > 0, let callback = onVoice else { return }
        var sum = 0.0
        recent.withUnsafeMutableBufferPointer { r in
            let keep = r.count - min(count, r.count)
            if keep > 0 { for i in 0..<keep { r[i] = r[i + count] } }
            for i in 0..<min(count, r.count) {
                let v = Float(samples[count - min(count, r.count) + i]) / 32768
                r[keep + i] = v
                sum += Double(v * v)
            }
        }
        let level = min(1, pow((sum / Double(min(count, recent.count))).squareRoot() * 8, 0.6))
        let hz = PitchDetector.hz(recent)
        DispatchQueue.main.async { callback(level, hz) }
    }

    private func append(_ bytes: Data) {
        lock.lock()
        pending.append(bytes)
        var ready: [Data] = []
        while pending.count >= chunkBytes {
            ready.append(pending.prefix(chunkBytes))
            pending.removeFirst(chunkBytes)
        }
        lock.unlock()
        for chunk in ready { emit(chunk) }
    }

    private func emit(_ chunk: Data) {
        let level = Self.loudness(chunk)
        DispatchQueue.main.async { self.onChunk?(chunk, level) }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        // Send what is left, so the last words are not cut off.
        lock.lock()
        let rest = pending
        pending = Data()
        lock.unlock()
        if !rest.isEmpty { emit(rest) }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Loudness of 16-bit PCM, 0 to 1.
    static func loudness(_ data: Data) -> Double {
        let n = data.count / 2
        guard n > 0 else { return 0 }
        var sum = 0.0
        data.withUnsafeBytes { raw in
            let s = raw.bindMemory(to: Int16.self)
            for i in stride(from: 0, to: n, by: 4) { sum += Double(s[i]) * Double(s[i]) }
        }
        return (sum / Double((n + 3) / 4)).squareRoot() / 32768
    }
}
