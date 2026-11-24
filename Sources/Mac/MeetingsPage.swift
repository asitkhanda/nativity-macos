import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Meetings: start taking notes, write alongside the live transcript, and read back the notes afterwards.
struct MeetingsPage: View {
    @Environment(AppSettings.self) private var settings
    @Binding var openMeeting: UUID?
    private let meeting = MeetingController.shared
    @State private var saved: [SavedTranscript] = []

    var body: some View {
        Group {
            if meeting.isRecording {
                MeetingLive(controller: meeting)
            } else if let id = openMeeting {
                MeetingDetail(id: id, onBack: { openMeeting = nil; reload() })
            } else {
                home
            }
        }
        .animation(.smooth(duration: 0.3), value: meeting.isRecording)
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .nvMeetingUpdated)) { _ in reload() }
    }

    private func reload() { saved = TranscriptStore.shared.all().filter(\.isMeeting) }

    // MARK: Home

    private var home: some View {
        NvPage(title: "Meetings") {
            Button { Task { await meeting.start() } } label: {
                Label("Start notes", systemImage: "record.circle")
            }
            .buttonStyle(.glass(.primary))
            .keyboardShortcut("n", modifiers: .command)
            .disabled(meeting.phase == .starting)
        } content: {
            if let warning = meeting.warning { NvNote(symbol: "exclamationmark.triangle", text: warning, warning: true) }
            if saved.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "person.2.wave.2").font(.system(size: 30, weight: .light)).foregroundStyle(Color.nvMuted)
                    Text("No meetings yet").font(.system(size: 16, weight: .semibold))
                    Text("When a call starts Nativity offers to take notes, or press Start notes.")
                        .font(.system(size: 14)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 72)
            } else {
                ForEach(groups, id: \.day) { group in
                    NvSection(title: group.label) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { NvDivider() }
                            Button { openMeeting = item.id } label: {
                                NvRow(symbol: "doc.text", title: item.title ?? "Meeting", detail: meta(item)) {
                                    Text(item.date.formatted(.dateTime.hour().minute())).font(.system(size: 13)).foregroundStyle(Color.nvMuted)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private struct Group_ { let day: Date; let label: String; let items: [SavedTranscript] }

    private var groups: [Group_] {
        let cal = Calendar.current
        return Dictionary(grouping: saved) { cal.startOfDay(for: $0.date) }
            .map { day, items in
                let label = cal.isDateInToday(day) ? "Today" : cal.isDateInYesterday(day) ? "Yesterday" : day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                return Group_(day: day, label: label, items: items.sorted { $0.date > $1.date })
            }
            .sorted { $0.day > $1.day }
    }

    private func meta(_ item: SavedTranscript) -> String {
        var parts: [String] = []
        if let s = item.seconds { parts.append("\(max(1, Int(s / 60))) min") }
        if let app = item.source { parts.append(app) }
        parts.append(Languages.byId(item.language).name)
        return parts.joined(separator: " · ")
    }
}

// MARK: - Live

/// While a meeting is going: the notepad takes the page, and a glass bar at the bottom holds the timer, the transcript and Stop.
private struct MeetingLive: View {
    @Environment(AppSettings.self) private var settings
    let controller: MeetingController
    #if DEBUG
    @State private var showTranscript = CommandLine.arguments.contains("-showtranscript")
    #else
    @State private var showTranscript = false
    #endif

    var body: some View {
        @Bindable var c = controller
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Meeting title", text: $c.title).textFieldStyle(.plain).font(.system(size: 32, weight: .bold)).tracking(-0.8)
                    if let w = controller.warning { Text(w).font(.system(size: 13)).foregroundStyle(Color.nvDangerText).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading) }
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $c.notes).font(.system(size: 17)).scrollContentBackground(.hidden).lineSpacing(5).writingToolsBehavior(.disabled)
                            .padding(.leading, -5).frame(minHeight: 200)
                        if controller.notes.isEmpty {
                            Text("Write anything that matters. Nativity adds the rest from the call.")
                                .font(.system(size: 17)).foregroundStyle(Color.nvMuted.opacity(0.7)).padding(.top, 8).allowsHitTesting(false)
                        }
                    }
                }
                .padding(.horizontal, Space.page).padding(.top, 28).padding(.bottom, 96)
                .frame(maxWidth: Space.column, maxHeight: .infinity, alignment: .topLeading).frame(maxWidth: .infinity)
                bar
            }
            if showTranscript {
                Divider()
                transcript.frame(width: 320).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.3), value: showTranscript)
    }

    private var bar: some View {
        HStack(spacing: 14) {
            Circle().fill(Color.nvDanger).frame(width: 9, height: 9)
            Text(clock(controller.elapsed)).font(.system(size: 14, weight: .semibold).monospacedDigit())
            VoiceBars(level: { controller.transcriber?.level ?? 0 }, theme: settings.theme, count: 16, height: 18).frame(width: 90)
            Divider().frame(height: 18)
            Button { showTranscript.toggle() } label: { Label("Transcript", systemImage: "text.alignleft").lineLimit(1).fixedSize() }
                .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(showTranscript ? Color.nvAccentText : Color.nvMuted)
            Button { Task { await controller.stop() } } label: { Label("Stop", systemImage: "stop.fill").lineLimit(1).fixedSize() }
                .buttonStyle(.glass(.primary)).keyboardShortcut(".", modifiers: .command)
        }
        .padding(.leading, 20).padding(.trailing, 10).frame(height: 52).fixedSize()
        .nvGlassEffect(.regular, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
        .padding(.bottom, 24)
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Transcript").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted)
            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if controller.liveText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Listening…").foregroundStyle(Color.nvMuted)
                        } else {
                            (Text(controller.transcriber?.text ?? "") + Text(controller.transcriber?.partial ?? "").foregroundStyle(Color.nvMuted))
                        }
                    }
                    .font(.system(size: 15)).lineSpacing(5).frame(maxWidth: .infinity, alignment: .topLeading)
                    Color.clear.frame(height: 1).id("end")
                }
                .onChange(of: controller.liveText) { withAnimation(.smooth(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) } }
            }
        }
        .padding(22).frame(maxHeight: .infinity, alignment: .top)
        .background(Color.nvSurface.opacity(0.6))
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Detail

/// A finished meeting: the written-up notes, what you typed, and the transcript.
private struct MeetingDetail: View {
    let id: UUID
    let onBack: () -> Void
    @Environment(AppSettings.self) private var settings
    @State private var item: SavedTranscript?
    #if DEBUG
    @State private var tab: Tab = CommandLine.arguments.contains("-transcripttab") ? .transcript : .notes
    #else
    @State private var tab: Tab = .notes
    #endif
    @State private var writing = false
    @State private var confirmDelete = false

    enum Tab: String, CaseIterable, Identifiable { case notes = "Notes", transcript = "Transcript"; var id: String { rawValue } }

    var body: some View {
        VStack(spacing: 0) {
            if let item {
                header(item)
                ScrollView {
                    Group {
                        switch tab {
                        case .notes: notesTab(item)
                        case .transcript: transcriptTab(item)
                        }
                    }
                    .padding(.horizontal, Space.page).padding(.vertical, 28)
                    .frame(maxWidth: Space.column).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
        }
        .onAppear { reload(); DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) } }
        .onReceive(NotificationCenter.default.publisher(for: .nvMeetingUpdated)) { _ in reload() }
        .confirmationDialog("Delete this meeting?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { TranscriptStore.shared.delete(id); onBack() }
        } message: { Text("The notes and transcript are removed from this Mac. This cannot be undone.") }
    }

    private func reload() { item = TranscriptStore.shared.all().first { $0.id == id } }

    private func header(_ item: SavedTranscript) -> some View {
        HStack(spacing: 12) {
            Button { onBack() } label: { Image(systemName: "chevron.left").frame(width: 20, height: 20) }
                .buttonStyle(.glass(.secondary)).keyboardShortcut(.escape, modifiers: [])
            VStack(alignment: .leading, spacing: 2) {
                TextField("Title", text: Binding(get: { item.title ?? "" }, set: { rename($0) })).textFieldStyle(.plain).font(.system(size: 22, weight: .bold))
                Text(subtitle(item)).font(.system(size: 12)).foregroundStyle(Color.nvMuted).lineLimit(1).truncationMode(.tail)
            }
            Spacer()
            Picker("", selection: $tab) { ForEach(Tab.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(width: 190).labelsHidden()
            Button { Platform.copy(tab == .notes ? notesText(item) : item.text) } label: { Image(systemName: "doc.on.doc") }.help("Copy")
            Button { export(item) } label: { Image(systemName: "square.and.arrow.up") }.help("Export as Markdown")
            Button { confirmDelete = true } label: { Image(systemName: "trash") }.help("Delete")
        }
        .buttonStyle(.plain).font(.system(size: 14))
        .padding(.horizontal, Space.page).padding(.top, 22).padding(.bottom, 6)
        .frame(maxWidth: Space.column).frame(maxWidth: .infinity)
    }

    private func subtitle(_ item: SavedTranscript) -> String {
        var parts = [item.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())]
        if let s = item.seconds { parts.append("\(max(1, Int(s / 60))) min") }
        if let app = item.source { parts.append(app) }
        return parts.joined(separator: " · ")
    }

    private func rename(_ title: String) {
        guard var current = item else { return }
        current.title = title
        item = current
        try? TranscriptStore.shared.save(current)
    }

    @ViewBuilder private func notesTab(_ item: SavedTranscript) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if let text = item.enhanced {
                section("", text)
                if let method = item.summaryMethod, method == Summarizer.Method.highlights.rawValue {
                    Text("Written from the key sentences, because the Mac's language model is not available for this language.")
                        .font(.system(size: 12)).foregroundStyle(Color.nvMuted)
                }
            } else if writing || MeetingController.shared.summarizing == item.id {
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Writing your notes…").foregroundStyle(Color.nvMuted) }
            } else if !item.segments.isEmpty {
                Button { Task { await write(item) } } label: { Label("Write notes from the transcript", systemImage: "sparkles") }
                    .buttonStyle(.nv(.tint)).frame(maxWidth: 320)
            }
            if let typed = item.notes, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { section("What you typed", typed) }
            if item.enhanced != nil {
                Button { Task { await write(item) } } label: { Label("Write again", systemImage: "arrow.clockwise") }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvAccentText).disabled(writing)
            }
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1).foregroundStyle(Color.nvMuted) }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    if ["Summary", "Key points", "Action items", "Your notes"].contains(line) {
                        Text(line).font(.system(size: 17, weight: .bold)).padding(.top, 10)
                    } else if line.isEmpty {
                        Color.clear.frame(height: 2)
                    } else {
                        Text(line).font(.system(size: 16)).lineSpacing(4)
                    }
                }
            }
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func transcriptTab(_ item: SavedTranscript) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(item.segments) { seg in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(stamp(seg.start)).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Color.nvMuted).frame(width: 44, alignment: .trailing)
                    Text(seg.text).font(.system(size: 16)).lineSpacing(4).textSelection(.enabled)
                }
            }
            if item.segments.isEmpty { Text("Nothing was heard.").foregroundStyle(Color.nvMuted) }
        }
    }

    private func stamp(_ t: Double?) -> String {
        guard let t else { return "" }
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private func notesText(_ item: SavedTranscript) -> String {
        [item.enhanced, item.notes.flatMap { $0.isEmpty ? nil : "Your notes\n" + $0 }].compactMap { $0 }.joined(separator: "\n\n")
    }

    private func write(_ item: SavedTranscript) async {
        writing = true
        let out = await MeetingNotes.enhance(transcript: item.text, notes: item.notes ?? "", language: item.language, title: item.title ?? "Meeting")
        var updated = item
        updated.enhanced = out.text
        updated.summaryMethod = out.method
        try? TranscriptStore.shared.save(updated)
        self.item = updated
        writing = false
    }

    private func export(_ item: SavedTranscript) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = (item.title ?? "Meeting").replacingOccurrences(of: "/", with: "-") + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var md = "# \(item.title ?? "Meeting")\n\n*\(subtitle(item))*\n\n"
        if let e = item.enhanced { md += e + "\n\n" }
        if let n = item.notes, !n.isEmpty { md += "## Your notes\n\n\(n)\n\n" }
        md += "## Transcript\n\n" + item.segments.map { "**\(stamp($0.start))** \($0.text)" }.joined(separator: "\n\n") + "\n"
        try? md.write(to: url, atomically: true, encoding: .utf8)
    }
}
