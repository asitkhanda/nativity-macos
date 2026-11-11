import SwiftUI

/// The transcripts kept on this phone, newest first.
struct SavedList: View {
    @Environment(AppSettings.self) private var settings
    @State private var items: [SavedTranscript] = TranscriptStore.shared.all()

    var body: some View {
        ScrollView {
            if items.isEmpty {
                VStack(spacing: 10) {
                    KIcon(icon: .saveTranscripts, size: 64)
                    Text("No saved transcripts").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text(settings.experimental.saveTranscripts
                         ? "Each recording is kept here when you stop."
                         : "Turn on Save transcripts in Experimental, then record.")
                        .font(.system(size: 14)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                }
                .padding(.top, 80).padding(.horizontal, 32).frame(maxWidth: .infinity)
            } else {
                GlassEffectContainer(spacing: 12) {
                    LazyVStack(spacing: 12) {
                        ForEach(items) { item in
                            NavigationLink { SavedDetail(id: item.id) } label: { row(item) }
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
        .navigationTitle("Saved transcripts")
        .inlineNavTitle()
        .onAppear { items = TranscriptStore.shared.all() }
    }

    private func row(_ item: SavedTranscript) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(item.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted)
                Chip(text: Languages.byId(item.language).name)
                Spacer()
            }
            Text(item.segments.first?.text ?? "")
                .font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.nvInk).lineLimit(2)
            if item.segments.count > 1 {
                Text("\(item.segments.count) lines").font(.system(size: 13)).foregroundStyle(Color.nvMuted)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
    }
}

struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.nvAccentText)
            .padding(.horizontal, 10).frame(height: 24)
            .background(Color.nvTint, in: .capsule)
    }
}
