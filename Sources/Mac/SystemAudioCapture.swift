import AVFoundation
import CoreAudio

enum SystemAudioError: LocalizedError {
    case tap(OSStatus), device(OSStatus), format, start(OSStatus)
    var errorDescription: String? {
        switch self {
        case .tap(let s): "Could not listen to the Mac's sound (\(s)). Allow Nativity under Privacy & Security, System audio recording."
        case .device(let s): "Could not set up the sound capture (\(s))."
        case .format: "The Mac's sound is in a format Nativity cannot read."
        case .start(let s): "Could not start the sound capture (\(s))."
        }
    }
}

/// Listens to everything the Mac plays, as 16 kHz mono 16-bit PCM in 100 ms chunks, with no bot and no virtual driver: a Core
/// Audio process tap on the whole system, read through a private aggregate device. Nativity's own sound is left out.
/// The first start makes macOS ask for permission.
final class SystemAudioCapture: AudioSource {
    var onChunk: ((Data, Double) -> Void)?
    var onVoice: ((Double, Double?) -> Void)?

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "nativity.systemaudio", qos: .userInitiated)
    private let lock = NSLock()
    private var pending = Data()
    private let chunkBytes = sampleRate / 10 * 2
    private var converter: AVAudioConverter?
    private var inFormat: AVAudioFormat?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true)!
    private var recent = [Float](repeating: 0, count: PitchDetector.window)
    private(set) var running = false

    func start() throws {
        guard !running else { return }
        // Leave this app's own sound out, so a chime from Nativity never ends up in the notes.
        var excluded: [AudioObjectID] = []
        if let own = Self.processObject(pid: getpid()) { excluded = [own] }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        description.uuid = UUID()
        description.name = "Nativity system audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw SystemAudioError.tap(status) }

        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &asbd)
        guard status == noErr, let format = AVAudioFormat(streamDescription: &asbd), let conv = AVAudioConverter(from: format, to: outFormat) else {
            teardown(); throw SystemAudioError.format
        }
        inFormat = format
        converter = conv

        var aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Nativity system audio",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        if let uid = Self.defaultOutputUID() {
            aggregate[kAudioAggregateDeviceMainSubDeviceKey] = uid
            aggregate[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: uid]]
        }
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { teardown(); throw SystemAudioError.device(status) }

        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, _, _, _ in
            self?.handle(input)
        }
        guard status == noErr else { teardown(); throw SystemAudioError.start(status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { teardown(); throw SystemAudioError.start(status) }
        running = true
    }

    func stop() {
        guard running || tapID != kAudioObjectUnknown else { return }
        running = false
        teardown()
        lock.lock(); let rest = pending; pending = Data(); lock.unlock()
        if !rest.isEmpty { emit(rest) }
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID { AudioDeviceStop(aggregateID, procID); AudioDeviceDestroyIOProcID(aggregateID, procID) }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    deinit { teardown() }

    // MARK: Reading

    private func handle(_ input: UnsafePointer<AudioBufferList>) {
        guard let inFormat, let converter,
              let buffer = AVAudioPCMBuffer(pcmFormat: inFormat, bufferListNoCopy: input, deallocator: nil), buffer.frameLength > 0 else { return }
        let ratio = outFormat.sampleRate / inFormat.sampleRate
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
        let count = Int(out.frameLength)
        append(Data(bytes: samples, count: count * 2))
        listen(samples, count: count)
    }

    private func listen(_ samples: UnsafePointer<Int16>, count: Int) {
        guard count > 0, let callback = onVoice else { return }
        var sum = 0.0
        recent.withUnsafeMutableBufferPointer { r in
            let take = min(count, r.count)
            let keep = r.count - take
            if keep > 0 { for i in 0..<keep { r[i] = r[i + take] } }
            for i in 0..<take {
                let v = Float(samples[count - take + i]) / 32768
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
        let level = AudioCapture.loudness(chunk)
        DispatchQueue.main.async { self.onChunk?(chunk, level) }
    }

    // MARK: Core Audio lookups

    private static func processObject(pid: pid_t) -> AudioObjectID? {
        var pid = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    private static func defaultOutputUID() -> String? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr, device != kAudioObjectUnknown else { return nil }
        var uid: Unmanaged<CFString>?
        var usize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var uaddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &uaddr, 0, nil, &usize, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}

/// The microphone and the Mac's own sound, mixed into the one stream the speech model reads. Either may be missing.
/// Both arrive on the main queue; a timer passes on everything that has arrived, levelled and blended by `AudioMixer`.
final class MixedCapture: AudioSource {
    var onChunk: ((Data, Double) -> Void)?
    var onVoice: ((Double, Double?) -> Void)?

    private let mic: AudioCapture?
    private let system: SystemAudioCapture?
    private var mixer = AudioMixer()
    private var timer: Timer?
    /// Set when starting the Mac's sound failed but the microphone is working, so the meeting still goes on.
    private(set) var systemError: String?
    /// Audio that had to be thrown away because a source fell far behind. Should stay 0.
    var droppedSamples: Int { mixer.dropped }

    init(microphone: Bool, systemAudio: Bool) {
        mic = microphone ? AudioCapture() : nil
        system = systemAudio ? SystemAudioCapture() : nil
    }

    func start() throws {
        mic?.onChunk = { [weak self] data, _ in self?.mixer.addMicrophone(Self.samples(data)) }
        system?.onChunk = { [weak self] data, _ in self?.mixer.addSystem(Self.samples(data)) }
        (mic ?? nil)?.onVoice = { [weak self] l, hz in self?.onVoice?(l, hz) }
        if mic == nil { system?.onVoice = { [weak self] l, hz in self?.onVoice?(l, hz) } }
        if let system {
            do { try system.start() } catch {
                // Without the Mac's sound the microphone alone still makes useful notes.
                if mic == nil { throw error }
                systemError = error.localizedDescription
            }
        }
        if let mic { try mic.start() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        mic?.stop(); system?.stop()
        // Whatever is left, mixed and sent, so the last words are not cut off.
        send(mixer.drain(flush: true))
    }

    private static func samples(_ data: Data) -> [Int16] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }

    private func tick() { send(mixer.drain()) }

    private func send(_ blocks: [[Int16]]) {
        for block in blocks {
            let data = block.withUnsafeBufferPointer { Data(buffer: $0) }
            onChunk?(data, AudioCapture.loudness(data))
        }
    }
}
