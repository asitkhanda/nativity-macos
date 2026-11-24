import AppKit
import EventKit
import SwiftUI

/// Meeting notes, in the way Granola does them: no bot joins the call. Nativity listens to the microphone and to what the Mac
/// plays, writes the words as they are said, and lets you type rough notes alongside. When the meeting ends it writes up the
/// notes from both.
@MainActor @Observable
final class MeetingController {
    static let shared = MeetingController()

    enum Phase: Equatable { case idle, starting, recording, finishing }

    private(set) var phase: Phase = .idle
    var title = ""
    /// What the person types during the meeting.
    var notes = ""
    private(set) var startedAt = Date()
    private(set) var elapsed: TimeInterval = 0
    /// The app the call is in, when it is known.
    private(set) var source: String?
    /// A problem worth telling the person about, such as the Mac's sound not being heard.
    private(set) var warning: String?
    /// The meeting that was just saved, so the page can open it.
    private(set) var finishedID: UUID?
    private(set) var transcriber: Transcriber?
    /// The meeting whose notes are being written now.
    private(set) var summarizing: UUID?

    @ObservationIgnored private var settings: AppSettings?
    @ObservationIgnored private var clock: Timer?
    /// (characters of text so far, seconds into the meeting), so each line can be given a time.
    @ObservationIgnored private var marks: [(Int, Double)] = []
    @ObservationIgnored private var panel: FloatingPanel<LiveMeetingPill>?

    var isRecording: Bool { phase != .idle }
    var liveText: String { transcriber.map { $0.text + $0.partial } ?? "" }

    func attach(settings: AppSettings) {
        self.settings = settings
        if panel == nil {
            panel = FloatingPanel(size: NSSize(width: 244, height: 100), anchor: .rightMiddle(inset: 14), clickThrough: false, movable: true,
                                  content: LiveMeetingPill(controller: self, settings: settings))
        }
    }

    /// Starts taking notes. `title` may be empty; the calendar or the time names it later.
    func start(title: String = "", source: String? = nil) async {
        guard let settings, phase == .idle else { return }
        if DictationController.shared.isBusy { DictationController.shared.cancel() }
        phase = .starting
        warning = nil
        finishedID = nil
        notes = ""
        self.source = source
        self.title = title
        marks = []

        let m = settings.meetings
        let capture = MixedCapture(microphone: m.microphone, systemAudio: m.systemAudio)
        let tr = Transcriber(source: capture)
        tr.savesTranscripts = false
        transcriber = tr
        let result = await tr.start(settings)
        switch result {
        case .ok:
            break
        case .noMic:
            warning = "Allow the microphone in System Settings to take notes."
            phase = .idle; transcriber = nil; return
        case .noKey:
            warning = tr.error ?? "Nativity is not ready for this language yet."
            phase = .idle; transcriber = nil; return
        }
        if let why = capture.systemError { warning = why }
        startedAt = Date()
        elapsed = 0
        phase = .recording
        if self.title.isEmpty, m.useCalendar, let name = CalendarNames.currentEventTitle() { self.title = name }
        clock = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if m.showPill { panel?.show() }
    }

    private func tick() {
        elapsed = Date().timeIntervalSince(startedAt)
        if let tr = transcriber, tr.text.count > (marks.last?.0 ?? 0) { marks.append((tr.text.count, elapsed)) }
        // A problem with the speech model during the meeting is shown on the live page instead of staying silent.
        if phase == .recording, let problem = transcriber?.error, warning != problem { warning = problem }
    }

    /// Ends the meeting, saves it, and writes the notes.
    func stop() async {
        guard phase == .recording, let tr = transcriber, let settings else { return }
        phase = .finishing
        clock?.invalidate(); clock = nil
        panel?.hide()
        await tr.stop()
        var waited = 0.0
        while tr.status != .idle, waited < 12 { try? await Task.sleep(for: .milliseconds(100)); waited += 0.1 }
        tick()
        let total = Date().timeIntervalSince(startedAt)
        let text = tr.text
        transcriber = nil

        let lines = toLines(text)
        guard !lines.isEmpty || !notes.trimmingCharacters(in: .whitespaces).isEmpty else { phase = .idle; return }
        var offset = 0
        var segments: [TranscriptSegment] = []
        let ns = text as NSString
        for line in lines {
            let from = min(offset, ns.length)
            let at = ns.range(of: line, range: NSRange(location: from, length: ns.length - from))
            if at.location != NSNotFound { offset = at.location + at.length }
            let t = marks.first { $0.0 >= offset }?.1 ?? total
            segments.append(TranscriptSegment(text: line, start: max(0, t - 2), end: nil))
        }
        let name = title.trimmingCharacters(in: .whitespaces).isEmpty ? Self.defaultTitle(startedAt) : title
        var saved = SavedTranscript(date: startedAt, language: settings.data.language,
                                    engine: settings.data.provider == .offline ? settings.offlineTier.rawValue : (settings.data.provider?.rawValue ?? ""),
                                    segments: segments)
        saved.kind = "meeting"; saved.title = name; saved.notes = notes; saved.source = source; saved.seconds = total
        try? TranscriptStore.shared.save(saved)
        finishedID = saved.id
        phase = .idle
        NotificationCenter.default.post(name: .nvOpenMeetings, object: saved.id)

        if settings.meetings.autoSummary, !lines.isEmpty {
            summarizing = saved.id
            defer { summarizing = nil }
            let out = await MeetingNotes.enhance(transcript: text, notes: notes, language: settings.data.language, title: name)
            saved.enhanced = out.text
            saved.summaryMethod = out.method
            try? TranscriptStore.shared.save(saved)
            NotificationCenter.default.post(name: .nvMeetingUpdated, object: saved.id)
        }
        notes = ""; title = ""
    }

    #if DEBUG
    /// Shows the live indicator as if a meeting were running, for checking how it looks.
    func debugLive() {
        let tr = Transcriber(source: AudioCapture())
        transcriber = tr
        startedAt = Date().addingTimeInterval(-754); elapsed = 754
        if CommandLine.arguments.contains("-livewarn") { warning = "No sound from your Mac yet. If others are speaking, allow System audio recording in Privacy & Security." }
        phase = .recording
        panel?.show()
    }
    #endif

    func discard() async {
        guard let tr = transcriber else { return }
        clock?.invalidate(); clock = nil
        panel?.hide()
        await tr.stop()
        transcriber = nil
        phase = .idle
        notes = ""; title = ""
    }

    static func defaultTitle(_ date: Date) -> String {
        "Meeting · " + date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}

extension Notification.Name {
    static let nvMeetingUpdated = Notification.Name("nativity.meetingUpdated")
}

/// The title of the calendar event that is on now, if the person has allowed it.
enum CalendarNames {
    static func currentEventTitle() -> String? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let store = EKEventStore()
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600), end: now.addingTimeInterval(900), calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.startDate <= now.addingTimeInterval(900) && $0.endDate > now }
            .sorted { abs($0.startDate.timeIntervalSince(now)) < abs($1.startDate.timeIntervalSince(now)) }
        return events.first?.title
    }
}

/// The small indicator that floats at the edge of the screen during a meeting, so you can get back to the notes or stop.
struct LiveMeetingPill: View {
    let controller: MeetingController
    let settings: AppSettings

    var body: some View {
        HStack(spacing: 10) {
            Button { NSApp.activate(); NotificationCenter.default.post(name: .nvOpenMeetings, object: nil) } label: {
                HStack(spacing: 8) {
                    Circle().fill(Color.nvDanger).frame(width: 9, height: 9)
                    Text(clock(controller.elapsed)).font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
                    VoiceBars(level: { controller.transcriber?.level ?? 0 }, theme: settings.theme, count: 7, height: 16).frame(width: 36)
                }
                .padding(.leading, 6)
            }
            .buttonStyle(.plain)
            Button { Task { await controller.stop() } } label: {
                Image(systemName: "stop.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(Color.nvDanger, in: .circle)
            }
            .buttonStyle(.plain)
            .help("Stop and write the notes")
        }
        .padding(.horizontal, 10).frame(width: 188, height: 52)
        .background(Capsule().fill(Color.black.opacity(0.42)))
        .nvGlassEffect(.regular.tint(Color.black.opacity(0.6)), in: .capsule)
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
        .frame(width: 244, height: 100)
        .environment(settings)
        .preferredColorScheme(.dark)
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
