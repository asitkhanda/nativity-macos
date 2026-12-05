import SwiftUI

/// One saved transcript. A glass bar along the top switches between the original and whatever the experimental features add:
/// the same words in Roman or Devanagari letters, an English translation, a summary. Everything is made on request, on the
/// phone, and kept with the transcript afterwards.
struct SavedDetail: View {
    let id: UUID
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var item: SavedTranscript?
    @State private var mode: Mode = .original
    @State private var busy = false
    @State private var progress = 0.0
    @State private var message: String?
    @State private var approximate = false

    enum Mode: String, CaseIterable, Identifiable {
        case original, hindi, english, mine, summary
        var id: String { rawValue }
    }

    private var exp: Experimental { settings.experimental }

    var body: some View {
        Group {
            if let item { content(item) } else { ProgressView() }
        }
        .background(Color.nvBg.ignoresSafeArea())
        .settingsListStyle()
        .macPage(item.map { Languages.byId($0.language).name } ?? "Transcript")
        .toolbar {
            ToolbarItemGroup(placement: .trailingBar) {
                if let item {
                    Button("Copy", systemImage: "doc.on.doc") { Platform.copy(shownText(item)) }
                    ShareLink(item: shownText(item))
                    Button("Delete", systemImage: "trash", role: .destructive) { TranscriptStore.shared.delete(item.id); dismiss() }
                }
            }
        }
        .task {
            item = TranscriptStore.shared.all().first { $0.id == id }
            #if DEBUG
            // `-snapmode english` opens on that tab, for checking the screen.
            if let i = CommandLine.arguments.firstIndex(of: "-snapmode"), i + 1 < CommandLine.arguments.count,
               let m = Mode.allCases.first(where: { $0.rawValue == CommandLine.arguments[i + 1] }) { if let item { choose(m, item) } }
            #endif
        }
    }

    // MARK: Layout

    private func content(_ item: SavedTranscript) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(item)
                modeBar(item)
                body(item)
                if let message { Note(text: message) }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 40)
            .frame(maxWidth: Platform.contentWidth).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func header(_ item: SavedTranscript) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(item.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                    .font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
            }
            HStack(spacing: 8) {
                Chip(text: Languages.byId(item.language).name)
                if exp.languageHints, TextLanguage.isMixed(item.text) {
                    let names = Script.histogram(item.text).prefix(2).map { $0.script.rawValue.capitalized }.joined(separator: " + ")
                    Chip(text: "Mixed writing · \(names)")
                }
            }
        }
    }

    /// Only the views that are switched on and can work for this language get a button.
    private func availableModes(_ item: SavedTranscript) -> [Mode] {
        var out: [Mode] = [.original]
        if exp.translation {
            // Anything the model can read reaches English first, and English can go out to Hindi or to the reader's own language.
            let src = item.language
            let canRead = src == "en" || TranslationService.modelLanguage(for: src) != nil
            if canRead, src != "hi" { out.append(.hindi) }
            if canRead, src != "en" { out.append(.english) }
            if canRead, let mine = exp.myLanguage, mine != src, mine != "hi", mine != "en", IndicText.flores[mine] != nil { out.append(.mine) }
        }
        if exp.summary { out.append(.summary) }
        return out
    }

    private func modeBar(_ item: SavedTranscript) -> some View {
        let modes = availableModes(item)
        return Group {
            #if os(macOS)
            if modes.count > 1 {
                NvSegmented(selection: Binding(get: { mode }, set: { choose($0, item) }), options: modes, label: { label($0) })
            }
            #else
            if modes.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    NvGlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(modes) { m in
                                Button { choose(m, item) } label: {
                                    Text(label(m)).font(.nv(size: 15, weight: .semibold))
                                        .foregroundStyle(mode == m ? Color.white : Color.nvInk)
                                        .padding(.horizontal, 16).frame(height: 40)
                                }
                                .buttonStyle(.plain)
                                .nvGlassEffect(mode == m ? .regular.tint(Color.accent600.opacity(0.85)).interactive() : .regular.interactive(), in: .capsule)
                                .accessibilityAddTraits(mode == m ? .isSelected : [])
                            }
                        }
                    }
                }
                .scrollClipDisabled()
            }
            #endif
        }
    }

    private func label(_ m: Mode) -> String {
        switch m {
        case .original: "Original"
        case .hindi: "हिन्दी"
        case .english: "English"
        case .mine: exp.myLanguage.map { Languages.byId($0).native } ?? "My language"
        case .summary: "Summary"
        }
    }

    /// The language id a translation tab shows, or nil for the other tabs.
    private func targetId(_ m: Mode) -> String? {
        switch m {
        case .hindi: "hi"
        case .english: "en"
        case .mine: exp.myLanguage
        default: nil
        }
    }

    @ViewBuilder private func body(_ item: SavedTranscript) -> some View {
        let size = settings.data.fontSize * 0.8
        if busy {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: progress > 0 ? progress : nil)
                Text(targetId(mode) != nil ? "Translating on this \(Platform.device)…" : "Working…").font(.nv(size: 14)).foregroundStyle(Color.nvMuted)
            }
            .padding(.vertical, 24)
        } else {
            let lines = toLines(shownText(item))
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.nv(size: size, weight: .regular)).lineSpacing(size * 0.3).textSelection(.enabled)
                        .foregroundStyle(Color.nvInk).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: What is shown

    private func shownText(_ item: SavedTranscript) -> String {
        switch mode {
        case .original: item.text
        case .hindi, .english, .mine: targetId(mode).flatMap { item.translations[$0] } ?? ""
        case .summary: item.summary ?? ""
        }
    }

    private func choose(_ m: Mode, _ item: SavedTranscript) {
        withAnimation(.smooth) { mode = m }
        message = nil
        switch m {
        case .hindi, .english, .mine:
            guard let target = targetId(m) else { break }
            if item.translations[target] == nil { Task { await translate(item, to: target) } }
            else { message = translationNote(item, target) }
        case .summary where item.summary == nil: Task { await summarise(item) }
        case .summary: message = item.summaryMethod.flatMap(Self.methodNote)
        case .original: break
        }
    }

    private func translationNote(_ item: SavedTranscript, _ target: String) -> String? {
        if let t = TranslationService.modelLanguage(for: item.language), t.approximate { return Reason.dialectViaHindi.message }
        if target == "en" || item.language == "en" { return nil }
        return "Translated through English, so some meaning can be lost. Check anything important."
    }

    private static func methodNote(_ raw: String) -> String? {
        switch Summarizer.Method(rawValue: raw) {
        case .appleModel: "Written by this \(Platform.device)'s language model. Check it against the original."
        case .appleModelOnEnglish: "Written by this \(Platform.device)'s language model from the English translation. Check it against the original."
        case .highlights: "The key sentences, taken as the speaker said them."
        case nil: nil
        }
    }

    private func translate(_ current: SavedTranscript, to target: String) async {
        busy = true; progress = 0
        defer { busy = false }
        do {
            var updated = current
            if target == "en" {
                let out = try await TranslationService.shared.translate(current.text, language: current.language) { p in
                    Task { @MainActor in progress = p }
                }
                updated.translations["en"] = out.english
            } else {
                let out = try await TranslationService.shared.translate(current.text, from: current.language, to: target,
                                                                         englishIn: current.translations["en"]) { p in
                    Task { @MainActor in progress = p }
                }
                updated.translations[target] = out.text
                if let english = out.english { updated.translations["en"] = english }
            }
            try? TranscriptStore.shared.save(updated)
            item = updated
            message = translationNote(updated, target)
        } catch {
            message = error.localizedDescription
            mode = .original
        }
    }

    private func summarise(_ current: SavedTranscript) async {
        busy = true
        defer { busy = false }
        let out = await Summarizer.summarize(current.text, language: current.language, english: current.translations["en"])
        var updated = current
        updated.summary = out.text
        updated.summaryMethod = out.method.rawValue
        try? TranscriptStore.shared.save(updated)
        item = updated
        message = [out.note, Self.methodNote(out.method.rawValue)].compactMap { $0 }.first
    }
}

private struct Note: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .nvSurface(RoundedRectangle(cornerRadius: Note.radius, style: .continuous))
    }

    #if os(macOS)
    static let radius: CGFloat = Space.card
    #else
    static let radius: CGFloat = 18
    #endif
}
