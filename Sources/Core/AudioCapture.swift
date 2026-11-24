import AVFoundation
#if os(macOS)
import CoreAudio
import AudioToolbox
#endif

/// Something that produces 16 kHz mono 16-bit PCM in 100 ms chunks, with a loudness reading for each: the microphone, the Mac's
/// own sound output, or a mix of both.
protocol AudioSource: AnyObject {
    /// Called on the main queue.
    var onChunk: ((Data, Double) -> Void)? { get set }
    /// A reading of the voice about every 40 ms: loudness (0 to 1) and pitch in Hz. Called on the main queue.
    var onVoice: ((Double, Double?) -> Void)? { get set }
    func start() throws
    func stop()
}

/// Captures the microphone as 16 kHz mono 16-bit PCM in 100 ms chunks, with a loudness reading for each.
final class AudioCapture: AudioSource {
    // A new engine for every recording, dropped when it ends, so nothing holds the microphone (and a Bluetooth speaker in its low-quality
    // call mode) between dictations.
    private var engine = AVAudioEngine()
    /// The engine is only touched when it is really recording. Merely asking an engine for its input makes macOS open the default
    /// microphone; when that belongs to a Bluetooth speaker, the speaker drops into call mode and can disconnect, and the call blocks.
    private var engineInUse = false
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
        #if os(macOS)
        // A Bluetooth speaker or headset that is also the default microphone drops into its low-quality call mode, with the volume
        // lowered and some apps (video players) refusing to play, as soon as it is recorded from. The Mac's own microphone does not
        // have that cost, so it is used instead, through a capture session that leaves the output alone.
        if let mic = chosenDevice() { try startSession(with: mic); return }
        #endif
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        #endif

        // A start while still running (a quick second press) must not stack a second tap on the same input.
        if engineInUse { engine.inputNode.removeTap(onBus: 0); engine.stop(); engineInUse = false }
        engine = AVAudioEngine()
        engineInUse = true
        let input = engine.inputNode
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true) else { throw NSError(domain: "Audio", code: 1) }
        // The converter is made from the first buffer's own format, so it is right whichever device the audio really comes from.
        var converter: AVAudioConverter?
        var converterFrom: AVAudioFormat?

        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buffer, _ in
            guard let self else { return }
            if converter == nil || converterFrom != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: outFormat)
                converterFrom = buffer.format
            }
            guard let converter else { return }
            let ratio = Double(sampleRate) / buffer.format.sampleRate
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
        #if os(macOS)
        // Stopping a capture session can take a while, so it is done away from the main thread.
        if let session { self.session = nil; sink = nil; DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() } }
        #endif
        if engineInUse {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            engine.reset()
            // Let go of the engine altogether; the next recording makes its own.
            engine = AVAudioEngine()
            engineInUse = false
        }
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

    #if os(macOS)
    private var session: AVCaptureSession?

    /// "builtin" (the Mac's own microphone), "default" (as macOS has it), or a device's id.
    var microphoneID = "builtin"

    /// The device to record from through a capture session, or nil to use the system default through the audio engine.
    private func chosenDevice() -> AVCaptureDevice? {
        switch microphoneID {
        case "default": return nil
        // The Mac's own microphone is the rule: a Bluetooth speaker or headset that is recorded from drops to low-quality call sound with
        // lowered volume, so it is used only when the person picks it. A Mac with no microphone of its own uses the system default.
        case "builtin", "auto": return Self.builtInMicrophone()
        // A device that has since been unplugged falls back to the Mac's own.
        default: return AVCaptureDevice(uniqueID: microphoneID) ?? Self.builtInMicrophone()
        }
    }

    struct Microphone: Hashable { let id: String; let name: String; let bluetooth: Bool; let builtIn: Bool }

    /// The microphones that can be chosen right now.
    static func microphones() -> [Microphone] {
        let bluetooth = [Int32(bitPattern: kAudioDeviceTransportTypeBluetooth), Int32(bitPattern: kAudioDeviceTransportTypeBluetoothLE)]
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
            .map { Microphone(id: $0.uniqueID, name: $0.localizedName, bluetooth: bluetooth.contains($0.transportType), builtIn: $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn)) }
    }

    /// The name of the microphone macOS has chosen, for the "System default" line.
    static var systemDefaultName: String? { AVCaptureDevice.default(for: .audio)?.localizedName }
    private var sink: MicSink?

    /// Receives the capture session's audio, already as 16 kHz mono 16-bit, and hands it on as 100 ms chunks.
    private final class MicSink: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
        let handle: (UnsafePointer<Int16>, Int) -> Void
        init(_ handle: @escaping (UnsafePointer<Int16>, Int) -> Void) { self.handle = handle }
        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
            var length = 0
            var pointer: UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &pointer) == noErr, let pointer else { return }
            pointer.withMemoryRebound(to: Int16.self, capacity: length / 2) { handle($0, length / 2) }
        }
    }

    private func startSession(with device: AVCaptureDevice) throws {
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw NSError(domain: "Audio", code: 2) }
        session.addInput(input)
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                                AVLinearPCMIsNonInterleaved: false]
        let sink = MicSink { [weak self] samples, count in
            guard let self, count > 0 else { return }
            self.append(Data(bytes: samples, count: count * 2))
            self.listen(samples, count: count)
        }
        output.setSampleBufferDelegate(sink, queue: DispatchQueue(label: "space.asit.nativity.mic", qos: .userInitiated))
        guard session.canAddOutput(output) else { throw NSError(domain: "Audio", code: 3) }
        session.addOutput(output)
        self.session = session; self.sink = sink
        session.startRunning()
    }

    /// The Mac's built-in microphone, if it has one.
    static func builtInMicrophone() -> AVCaptureDevice? {
        let builtIn = Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn)
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices.first { $0.transportType == builtIn }
    }
    #endif
}
