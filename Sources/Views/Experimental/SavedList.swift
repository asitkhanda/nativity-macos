import SwiftUI

/// The transcripts kept on this phone, newest first.
struct SavedList: View {
    @Environment(AppSettings.self) private var settings
    @State private var items: [SavedTranscript] = TranscriptStore.shared.all()

    var body: some View {
        #if os(macOS)
        @Bindable var settings = settings
        NvPage(title: "Saved transcripts", subtitle: items.isEmpty ? nil : "\(items.count) on this Mac") {
            NvSection(footer: "The text of each recording is kept on this Mac. No audio is kept.") {
                NvToggleRow(symbol: "folder", title: "Save transcripts", isOn: $settings.saveTranscripts)
            }
            if items.isEmpty {
                VStack(spacing: 8) {
                    KIcon(icon: .saveTranscripts, size: 52)
                    Text("No saved transcripts").font(.nv(size: 15, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(settings.saveTranscripts
                         ? "Each recording is kept here when you stop."
                         : "Saving is switched off. Turn on Save transcripts above, then record.")
                        .font(.nv(size: 13)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                }
                .padding(.vertical, 48).frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        PushLink { SavedDetail(id: item.id) } label: {
                            NvListRow(height: 52) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.segments.first?.text ?? "").font(.nv(size: 14, weight: .medium)).foregroundStyle(Color.nvInk).lineLimit(1)
                                    Text(item.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                                        .font(.nv(size: 12)).foregroundStyle(Color.nvMuted)
                                }
                                Spacer(minLength: 12)
                                NvChip(label: Languages.byId(item.language).name, dot: false)
                                if item.segments.count > 1 { Text("\(item.segments.count) lines").font(.nv(size: 12)).foregroundStyle(Color.nvMuted) }
                                Image(systemName: "chevron.right").font(.nv(size: 11, weight: .semibold)).foregroundStyle(Color.nvMuted)
                            }
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                TranscriptStore.shared.delete(item.id)
                                withAnimation(.smooth) { items.removeAll { $0.id == item.id } }
                            }
                        }
                    }
                }
            }
        }
        .onAppear { items = TranscriptStore.shared.all() }
        #else
        ScrollView {
            if items.isEmpty {
                VStack(spacing: 10) {
                    KIcon(icon: .saveTranscripts, size: 64)
                    Text("No saved transcripts").font(.nv(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(settings.saveTranscripts
                         ? "Each recording is kept here when you stop."
                         : "Saving is switched off. Turn on Save transcripts above, then record.")
                        .font(.nv(size: 14)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                }
                .padding(.top, 80).padding(.horizontal, 32).frame(maxWidth: .infinity)
            } else {
                NvGlassContainer(spacing: 12) {
                    LazyVStack(spacing: 12) {
                        ForEach(items) { item in
                            PushLink { SavedDetail(id: item.id) } label: { row(item) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        TranscriptStore.shared.delete(item.id)
                                        withAnimation(.smooth) { items.removeAll { $0.id == item.id } }
                                    }
                                }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
                .frame(maxWidth: Platform.contentWidth).frame(maxWidth: .infinity)
            }
        }
        .background(Color.groupedBackground.ignoresSafeArea())
        .settingsListStyle()
        .macPage("Saved transcripts")
        .onAppear { items = TranscriptStore.shared.all() }
        #endif
    }

    private func row(_ item: SavedTranscript) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(item.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted)
                Chip(text: Languages.byId(item.language).name)
                Spacer()
            }
            Text(item.segments.first?.text ?? "")
                .font(.nv(size: 19, weight: .semibold)).foregroundStyle(Color.nvInk).lineLimit(2)
            if item.segments.count > 1 {
                Text("\(item.segments.count) lines").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nvGlassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
    }
}

struct Chip: View {
    let text: String
    var body: some View {
        #if os(macOS)
        NvChip(label: text, dot: false)
        #else
        Text(text).font(.nv(size: 12, weight: .semibold)).foregroundStyle(Color.nvAccentText)
            .padding(.horizontal, 10).frame(height: 24)
            .background(Color.nvTint, in: .capsule)
        #endif
    }
}
