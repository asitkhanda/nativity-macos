import SwiftUI

/// The transcript, shown like lyrics: the newest line sits in the middle in the accent colour and the
/// older ones fade above it. Scroll freely to read back. New speech glides back to the middle.
struct TranscriptView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Transcriber.self) private var tr
    let live: Bool
    let height: CGFloat
    @State private var browsing = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let fade: [Double] = [1, 0.5, 0.28, 0.14]

    /// A line of the transcript. Words that are still tentative sit at the end of the newest line and are drawn lighter, so it is
    /// clear which part of the text may still change.
    private func lineText(_ line: String, tentative: String, hot: Bool) -> Text {
        let ink = hot ? Color.nvAccentText : Color.nvInk
        guard !tentative.isEmpty, line.hasSuffix(tentative) else { return Text(line).foregroundStyle(ink) }
        let head = String(line.dropLast(tentative.count))
        return Text(head).foregroundStyle(ink) + Text(tentative).foregroundStyle(ink.opacity(0.45))
    }

    var body: some View {
        let partial = tr.partial.trimmingCharacters(in: .whitespaces)
        let lines = toLines(tr.text + (partial.isEmpty ? "" : partial))
        // Larger screens are read from further away, so the text scales up with them.
        let size = settings.data.fontSize * (sizeClass == .regular ? 1.3 : 1)
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: height / 2)
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        let fromEnd = lines.count - 1 - i
                        let hot = live && !browsing && fromEnd == 0
                        lineText(line, tentative: fromEnd == 0 ? partial : "", hot: hot)
                            .font(.nv(size: hot ? size : size * 0.78, weight: hot ? .semibold : .regular))
                            .lineSpacing(size * 0.3)
                            .opacity(browsing || !live ? 1 : fade[min(fromEnd, fade.count - 1)])
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .animation(.smooth(duration: 0.4), value: fromEnd)
                            .animation(.smooth(duration: 0.4), value: browsing)
                            .id(i)
                    }
                    Color.clear.frame(height: 1).id("liveAnchor")
                    Color.clear.frame(height: max(0, height / 2 - 24))
                }
                .padding(.horizontal, 4)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { browsing = true }
            }
            .onChange(of: tr.text + tr.partial) {
                browsing = false
                guard !lines.isEmpty else { return }
                withAnimation(.smooth(duration: 0.45)) { proxy.scrollTo("liveAnchor", anchor: .center) }
            }
            .overlay(alignment: .bottom) {
                if live && browsing {
                    Button {
                        browsing = false
                        withAnimation(.smooth) { proxy.scrollTo("liveAnchor", anchor: .center) }
                    } label: {
                        Label("Back to live", systemImage: "arrow.down")
                            .font(.nv(size: 15, weight: .semibold))
                            .padding(.horizontal, 20).frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .nvGlassEffect(.regular.tint(Color.accent600.opacity(0.8)).interactive(), in: .capsule)
                    .padding(.bottom, 8)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.25), value: browsing)
        }
        .frame(height: height)
        .mask(
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: min(110, height * 0.25))
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: min(72, height * 0.16))
            }
        )
    }
}
