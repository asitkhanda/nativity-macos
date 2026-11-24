import AppKit
import CoreAudio
import AudioToolbox

/// Lowers the Mac's sound to nothing while you dictate and brings it back afterwards, so music or a video does not talk over you and is
/// not picked up by the microphone. What it lowered is also written down, so that if the app is quit or crashes in the middle, the
/// sound is put back the next time it opens.
@MainActor
final class SystemVolume {
    static let shared = SystemVolume()

    private var saved: (device: AudioDeviceID, volume: Float32)?
    /// Where the sound is on its way back to, until it has arrived. Quitting in the middle of the fade finishes it at once.
    private var returning: (device: AudioDeviceID, volume: Float32)?
    private var generation = 0
    private static let key = "space.asit.nativity.volumeToRestore"

    private var signals: [DispatchSourceSignal] = []

    private init() {
        // Quitting by a signal (the app is closed from outside) must not leave the sound lowered either.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.restoreNow() }
                Self.leave()
            }
            source.resume()
            signals.append(source)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restoreNow() }
            Self.leave()
        }
    }

    /// Ends the process without running the C++ clean-up that follows a normal exit. The English speech engine's graphics cleanup aborts
    /// there while its model is still loaded, which would show a crash report every time the app is quit. Everything that matters has
    /// been written by now.
    private static func leave() -> Never {
        UserDefaults.standard.synchronize()
        _exit(0)
    }

    /// Puts back the sound if an earlier run ended while it was lowered.
    func restorePending() {
        guard saved == nil, let record = UserDefaults.standard.dictionary(forKey: Self.key),
              let uid = record["uid"] as? String, let volume = record["volume"] as? Double, let device = Self.device(uid: uid) else { return }
        Self.set(volume: Float32(volume), on: device)
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    /// Lowers the sound, quickly but not with a click. Does nothing if it is already silent or cannot be changed.
    func duck(after delay: Double = 0) {
        guard saved == nil else { return }
        if let back = returning { Self.set(volume: back.volume, on: back.device); returning = nil }
        guard let device = Self.defaultOutput(), let volume = Self.volume(of: device), volume > 0.01, Self.isSettable(device) else { return }
        saved = (device, volume)
        if let uid = Self.uid(of: device) { UserDefaults.standard.set(["uid": uid, "volume": Double(volume)], forKey: Self.key) }
        generation += 1
        let mine = generation
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard self.generation == mine else { return }
            await self.ramp(device, from: volume, to: 0, seconds: 0.12, generation: mine)
        }
    }

    /// Brings the sound back to where it was.
    func restore() {
        guard let (device, volume) = saved else { return }
        saved = nil
        returning = (device, volume)
        generation += 1
        let mine = generation
        Task { @MainActor in
            await self.ramp(device, from: Self.volume(of: device) ?? 0, to: volume, seconds: 0.25, generation: mine, endAt: volume)
            // Only now is it back, so only now is the note of it dropped.
            if self.returning?.device == device, self.returning?.volume == volume { self.returning = nil; UserDefaults.standard.removeObject(forKey: Self.key) }
        }
    }

    private func restoreNow() {
        guard let (device, volume) = saved ?? returning else { return }
        saved = nil; returning = nil
        generation += 1
        Self.set(volume: volume, on: device)
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    private func ramp(_ device: AudioDeviceID, from: Float32, to: Float32, seconds: Double, generation mine: Int, endAt: Float32? = nil) async {
        let steps = 8
        for i in 1...steps {
            // A newer lower or restore replaced this one; leave it to that.
            guard generation == mine || endAt != nil else { return }
            Self.set(volume: from + (to - from) * Float32(i) / Float32(steps), on: device)
            try? await Task.sleep(for: .seconds(seconds / Double(steps)))
        }
        let target = endAt ?? to
        Self.set(volume: target, on: device)
        // A Bluetooth speaker answers volume changes a moment late, and a late answer to an earlier step can undo the last one. So the
        // value is checked a few times and put back if the speaker has moved it.
        for _ in 1...5 {
            try? await Task.sleep(for: .milliseconds(350))
            guard generation == mine || endAt != nil else { return }
            if let now = Self.volume(of: device), abs(now - target) > 0.004 { Self.set(volume: target, on: device) }
        }
    }

    // MARK: CoreAudio

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutput() -> AudioDeviceID? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice), id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    private static func volumeAddress() -> AudioObjectPropertyAddress {
        address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
    }

    private static func volume(of device: AudioDeviceID) -> Float32? {
        var a = volumeAddress(), v = Float32(0), size = UInt32(4)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    private static func isSettable(_ device: AudioDeviceID) -> Bool {
        var a = volumeAddress(), settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &a, &settable) == noErr && settable.boolValue
    }

    private static func set(volume: Float32, on device: AudioDeviceID) {
        var a = volumeAddress(), v = max(0, min(1, volume))
        AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
    }

    private static func uid(of device: AudioDeviceID) -> String? {
        var a = address(kAudioDevicePropertyDeviceUID), cf: CFString = "" as CFString, size = UInt32(MemoryLayout<CFString>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &cf) == noErr ? cf as String : nil
    }

    private static func device(uid: String) -> AudioDeviceID? {
        var a = address(kAudioHardwarePropertyTranslateUIDToDevice), id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var cf = uid as CFString
        let status = withUnsafeMutablePointer(to: &cf) { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<CFString>.size), $0, &size, &id) }
        return status == noErr && id != 0 ? id : nil
    }
}
