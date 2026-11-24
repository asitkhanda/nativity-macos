import AppKit
import CoreAudio
import SwiftUI

/// Notices when another app starts using the microphone, which is what a call looks like from outside, and offers to take
/// notes. The prompt is Nativity's own small window, not a system notification, so it can be managed in Nativity's Settings.
@MainActor @Observable
final class MeetingDetector {
    static let shared = MeetingDetector()

    struct Call: Equatable { let app: String; let bundleID: String }
    /// The call being offered right now.
    private(set) var offered: Call?

    @ObservationIgnored private var settings: AppSettings?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var firstSeen: [String: Date] = [:]
    @ObservationIgnored private var dismissed: Set<String> = []
    @ObservationIgnored private var panel: FloatingPanel<CallPrompt>?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    /// Apps that are calls. A browser counts too, because Meet and Teams on the web run there.
    private static let known: [(prefix: String, name: String)] = [
        ("us.zoom", "Zoom"), ("com.microsoft.teams", "Teams"), ("com.tinyspeck.slackmacgap", "Slack"), ("com.apple.FaceTime", "FaceTime"),
        ("net.whatsapp", "WhatsApp"), ("com.hnc.Discord", "Discord"), ("com.cisco.webex", "Webex"), ("Cisco-Systems.Spark", "Webex"),
        ("com.skype", "Skype"), ("com.google.Chrome", "your browser"), ("com.apple.Safari", "your browser"), ("company.thebrowser.Browser", "your browser"),
        ("com.microsoft.edgemac", "your browser"), ("org.mozilla.firefox", "your browser"), ("com.brave.Browser", "your browser"),
        ("com.loom", "Loom"), ("com.around", "Around"), ("app.tuple", "Tuple"), ("com.google.meet", "Meet"),
    ]

    func attach(settings: AppSettings) {
        self.settings = settings
        if panel == nil {
            panel = FloatingPanel(size: NSSize(width: 470, height: 110), anchor: .topRight(inset: 16), clickThrough: false,
                                  content: CallPrompt(detector: self, settings: settings))
        }
        reconfigure()
    }

    func reconfigure() {
        let on = settings?.meetings.detectCalls == true && settings?.data.onboarded == true && settings?.experimental.showsMeetings == true
        if on, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.poll() } }
        } else if !on {
            timer?.invalidate(); timer = nil
            hide()
        }
    }

    private func poll() {
        let using = Self.appsUsingMicrophone()
        let now = Date()
        for key in firstSeen.keys where !using.contains(where: { $0.bundleID == key }) {
            firstSeen[key] = nil
            dismissed.remove(key)
            if offered?.bundleID == key { hide() }
        }
        guard !MeetingController.shared.isRecording, !DictationController.shared.isBusy else { return }
        for call in using {
            if firstSeen[call.bundleID] == nil { firstSeen[call.bundleID] = now }
            // A moment of microphone use is not a call; four seconds of it is.
            guard now.timeIntervalSince(firstSeen[call.bundleID]!) >= 4, !dismissed.contains(call.bundleID), offered == nil else { continue }
            offer(call)
        }
    }

    private func offer(_ call: Call) {
        offered = call
        panel?.show()
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(25))
            if !Task.isCancelled { dismiss() }
        }
    }

    #if DEBUG
    func debugOffer() { offer(Call(app: "Zoom", bundleID: "us.zoom.xos")) }
    #endif

    func accept() {
        guard let call = offered else { return }
        dismissed.insert(call.bundleID)
        hide()
        Task { await MeetingController.shared.start(source: call.app == "your browser" ? nil : call.app) }
    }

    func dismiss() {
        if let call = offered { dismissed.insert(call.bundleID) }
        hide()
    }

    private func hide() { offered = nil; hideTask?.cancel(); panel?.hide() }

    // MARK: Who is using the microphone

    private static func appsUsingMicrophone() -> [Call] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &objects) == noErr else { return [] }
        let me = Bundle.main.bundleIdentifier ?? ""
        var found: [Call] = []
        for object in objects {
            var running: UInt32 = 0
            var rsize = UInt32(MemoryLayout<UInt32>.size)
            var raddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &raddr, 0, nil, &rsize, &running) == noErr, running != 0 else { continue }
            var cf: Unmanaged<CFString>?
            var bsize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var baddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &baddr, 0, nil, &bsize, &cf) == noErr, let cf else { continue }
            let id = cf.takeRetainedValue() as String
            guard id != me, !id.hasPrefix(me), let match = known.first(where: { id.hasPrefix($0.prefix) }) else { continue }
            // A browser's helper processes share the browser's name, so one entry stands for all of them.
            let key = known.first(where: { id.hasPrefix($0.prefix) })?.prefix ?? id
            if !found.contains(where: { $0.bundleID == key }) { found.append(Call(app: match.name, bundleID: key)) }
        }
        return found
    }
}

/// "Call detected": Nativity's own prompt, in the corner of the screen.
struct CallPrompt: View {
    let detector: MeetingDetector
    let settings: AppSettings

    var body: some View {
        let app = detector.offered?.app ?? ""
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(settings.theme.base.color().gradient).frame(width: 44, height: 44)
                Image(systemName: "person.2.wave.2.fill").font(.system(size: 18)).foregroundStyle(settings.theme.ink)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(app == "your browser" ? "Call detected" : "\(app) call detected").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.nvInk).lineLimit(1)
                Text("Take notes for this meeting?").font(.system(size: 13)).foregroundStyle(Color.nvMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Not now") { detector.dismiss() }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted)
            Button { detector.accept() } label: {
                Text("Take notes").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 32).background(Color.accent600, in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 470, height: 78)
        .nvGlassEffect(.regular, in: .rect(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
        .frame(width: 470, height: 110, alignment: .top)
        .environment(settings)
        .preferredColorScheme(settings.colorScheme)
    }
}
