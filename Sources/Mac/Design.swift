import SwiftUI

// The Mac's design language: calm, roomy and few things at a time. Pages sit in one centred column. Content lives in soft
// cards on Liquid Glass; each row has one small icon, one line of title and at most one line of explanation. Buttons are glass.

enum Space {
    static let page: CGFloat = 28        // page side padding (the same left edge as the pages built with a Form)
    static let column: CGFloat = 760     // widest reading column, side padding included
    static let section: CGFloat = 32     // between sections
    static let row: CGFloat = 16         // inside a row, top and bottom
    static let card: CGFloat = 20        // card corner radius
}

/// A faint wash of the theme colour behind everything, so the glass always has something to catch.
struct NvBackdrop: View {
    @Environment(AppSettings.self) private var settings
    var body: some View {
        ZStack {
            Color.nvBg
            RadialGradient(colors: [settings.theme.base.color(0.13), .clear], center: .topLeading, startRadius: 0, endRadius: 620)
            RadialGradient(colors: [settings.theme.accents[3].color(0.09), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 560)
        }
        .ignoresSafeArea()
    }
}

/// A page: a big title, an optional action beside it, and the content in a centred column with room to breathe.
struct NvPage<Content: View, Action: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var action: Action
    @ViewBuilder var content: Content
    @State private var position = ScrollPosition()

    var body: some View {
        // The heading is a block of its own above the scrolling part, so nothing can ever scroll underneath it or show through it.
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                MacBackButton()
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 32, weight: .bold)).tracking(-0.8)
                    if let subtitle { Text(subtitle).font(.system(size: 15)).foregroundStyle(Color.nvMuted) }
                }
                Spacer(minLength: 16)
                DictateHint()
                action
            }
            .padding(.horizontal, Space.page).padding(.top, 28).padding(.bottom, 14)
            .frame(maxWidth: Space.column, alignment: .leading).frame(maxWidth: .infinity)

            ScrollView {
                // The sections keep their own breathing room.
                VStack(alignment: .leading, spacing: Space.section) { content }
                    .padding(.horizontal, Space.page).padding(.top, 14).padding(.bottom, 48)
                    .frame(maxWidth: Space.column, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            // A page opens at its top with nothing typing-focused: a text box that took the keyboard on its own would scroll the page down
            // to itself before anyone had looked at it.
            .onAppear {
                for delay in [0.0, 0.12] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        position.scrollTo(y: 0)
                    }
                }
            }
        }
        .background(NvBackdrop())
        #if DEBUG
        // `-scrolly 800` starts every page scrolled that far, to check the parts below the fold.
        .onAppear {
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "-scrolly"), i + 1 < a.count, let y = Double(a[i + 1]) { position.scrollTo(y: y) }
        }
        #endif
    }
}

extension NvPage where Action == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.subtitle = subtitle; self.action = EmptyView(); self.content = content()
    }
}

/// A muted label, then a card of rows.
struct NvSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted).padding(.leading, 6) }
            VStack(spacing: 0) { content }
                .nvCard()
            if let footer {
                Text(footer).font(.system(size: 12)).foregroundStyle(Color.nvMuted).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    /// The soft card: glass with a hairline edge, so it reads on a light page as well as a dark one.
    func nvCard(radius: CGFloat = Space.card) -> some View {
        self.nvGlassEffect(.regular, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
    }
}

/// A thin line between rows, inset to start under the text.
struct NvDivider: View {
    var inset: CGFloat = 66
    var body: some View { Rectangle().fill(Color.nvLine.opacity(0.7)).frame(height: 1).padding(.leading, inset) }
}

/// A row: a small icon tile, a title, one line of explanation, and whatever goes at the end.
struct NvRow<Trailing: View>: View {
    var symbol: String?
    var title: String
    var detail: String?
    var tint: Color = .nvAccentText
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            if let symbol {
                NvIcon(name: symbol, size: 18).foregroundStyle(tint)
                    .frame(width: 34, height: 34).background(Color.nvTint, in: .rect(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.nvInk)
                if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 16)
            trailing
        }
        .padding(.horizontal, 18).padding(.vertical, Space.row)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension NvRow where Trailing == EmptyView {
    init(symbol: String? = nil, title: String, detail: String? = nil, tint: Color = .nvAccentText) {
        self.symbol = symbol; self.title = title; self.detail = detail; self.tint = tint; self.trailing = EmptyView()
    }
}

/// A row with a switch.
struct NvToggleRow: View {
    var symbol: String?
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        NvRow(symbol: symbol, title: title, detail: detail) {
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).disabled(disabled)
        }
        .opacity(disabled ? 0.55 : 1)
    }
}

/// A row with a menu to choose from.
struct NvPickerRow<Value: Hashable>: View {
    var symbol: String?
    let title: String
    var detail: String?
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
        NvRow(symbol: symbol, title: title, detail: detail) {
            Menu {
                ForEach(options, id: \.self) { o in Button(label(o)) { selection = o } }
            } label: {
                HStack(spacing: 6) {
                    Text(label(selection)).font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(Color.nvInk).padding(.horizontal, 14).frame(height: 32)
                .nvGlassEffect(.regular.interactive(), in: .capsule)
                .overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
        }
    }
}

/// The compact glass button used inside rows and cards.
struct NvGlassButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind = .secondary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(kind == .primary ? Color.white : Color.nvInk)
            .padding(.horizontal, 16).frame(height: 32)
            .contentShape(.capsule)
        Group {
            if kind == .primary {
                label.nvGlassEffect(.regular.tint(Color.accent600).interactive(), in: .capsule)
            } else {
                label.nvGlassEffect(.regular.interactive(), in: .capsule)
                    .overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
            }
        }
        .opacity(enabled ? 1 : 0.45)
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == NvGlassButtonStyle {
    static func glass(_ kind: NvGlassButtonStyle.Kind) -> NvGlassButtonStyle { NvGlassButtonStyle(kind: kind) }
}

/// A short note on a tinted card: used for warnings and explanations, never alarming.
struct NvNote: View {
    var symbol = "info.circle"
    let text: String
    var action: (String, () -> Void)?
    var warning = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NvIcon(name: symbol, size: 17).foregroundStyle(warning ? Color.orange : Color.nvAccentText)
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.system(size: 13)).foregroundStyle(Color.nvInk.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                if let action { Button(action.0, action: action.1).buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText) }
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background((warning ? Color.orange.opacity(0.10) : Color.nvTint), in: .rect(cornerRadius: Space.card))
    }
}

// MARK: Text input

/// A one-line search field. It is AppKit's own search field, drawn bare, because a plain SwiftUI field makes macOS offer
/// "Fill code … From Messages" over it whenever a verification text has just arrived.
struct NvSearchField: NSViewRepresentable {
    @Binding var text: String
    var prompt: String
    var autofocus = false
    var onSubmit: () -> Void = {}

    func makeNSView(context: Context) -> NSSearchField {
        let f = NSSearchField()
        f.placeholderString = prompt
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 14)
        f.delegate = context.coordinator
        f.cell?.sendsActionOnEndEditing = false
        (f.cell as? NSSearchFieldCell)?.searchButtonCell = nil
        (f.cell as? NSSearchFieldCell)?.cancelButtonCell = nil
        if autofocus { DispatchQueue.main.async { f.window?.makeFirstResponder(f) } }
        return f
    }

    func updateNSView(_ f: NSSearchField, context: Context) {
        if f.stringValue != text { f.stringValue = text }
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: NvSearchField
        init(_ p: NvSearchField) { parent = p }
        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSSearchField { parent.text = f.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) { parent.onSubmit(); return true }
            return false
        }
    }
}

/// A glass pill holding a search field, the one search box used everywhere.
struct NvSearchBar: View {
    @Binding var text: String
    var prompt: String
    var autofocus = false
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.nvMuted)
            NvSearchField(text: $text, prompt: prompt, autofocus: autofocus, onSubmit: onSubmit).frame(height: 22)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.nvMuted) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).frame(height: 40)
        .nvGlassEffect(.regular, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.7), lineWidth: 1))
    }
}

/// A box of text that dictation can type into. A text view, not a field, so macOS does not offer to fill it from Messages.
struct NvTextArea: View {
    @Binding var text: String
    var placeholder: String
    var minHeight: CGFloat = 84
    var font: CGFloat = 16
    var centered = false

    var body: some View {
        ZStack(alignment: centered ? .top : .topLeading) {
            TextEditor(text: $text).font(.system(size: font)).scrollContentBackground(.hidden)
                .multilineTextAlignment(centered ? .center : .leading).writingToolsBehavior(.disabled)
                .padding(.horizontal, 13).padding(.vertical, 10)
            if text.isEmpty {
                Text(placeholder).font(.system(size: font)).foregroundStyle(Color.nvMuted.opacity(0.8))
                    .padding(.horizontal, 18).padding(.vertical, 10).allowsHitTesting(false)
            }
        }
        .frame(minHeight: minHeight)
    }
}


/// "Hold fn to dictate", at the right of every page's heading, so the one thing the app is for is always in view.
struct DictateHint: View {
    @Environment(AppSettings.self) private var settings
    private let dictation = DictationController.shared

    var body: some View {
        let d = settings.dictation
        let listening: Bool = { if case .listening = dictation.phase { true } else { false } }()
        HStack(spacing: 8) {
            KeyCap(label: d.trigger.short, size: 26, pressed: listening)
            Text(d.enabled ? "\(d.mode == .hold ? "Hold" : "Press") \(d.trigger.short) to dictate" : "Dictation is off")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted).lineLimit(1)
        }
    }
}


/// Beside the heading of a page that was opened from another page: one small button back to it. Pages opened from the sidebar have none.
struct MacBackButton: View {
    @Environment(\.macDepth) private var depth
    @Environment(\.macPop) private var pop

    var body: some View {
        if depth > 0, let pop {
            Button(action: pop) {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 34).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.nvInk)
            .nvGlassEffect(.regular.interactive(), in: .circle)
            .keyboardShortcut(.cancelAction)
            .help("Back")
        }
    }
}
