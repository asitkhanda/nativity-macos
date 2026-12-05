import SwiftUI

// The Mac's design language: calm, roomy and few things at a time. Pages sit in one centred column. Content lives in soft
// cards on Liquid Glass; each row has one small icon, one line of title and at most one line of explanation. Buttons are glass.

enum Space {
    static let page: CGFloat = 24        // page side padding (the same left edge as the pages built with a Form)
    static let column: CGFloat = 760     // widest reading column, side padding included
    static let section: CGFloat = 24     // between sections
    static let row: CGFloat = 13         // inside a row, top and bottom
    static let card: CGFloat = 14        // card corner radius (the same as the floating panel's)
    static let panelInset: CGFloat = 12  // the floating page panel's margin to the window edge
    static let panelRadius: CGFloat = 14
    static let rowHeight: CGFloat = 40   // one line of a list
    static let sidebarRow: CGFloat = 34
    static let sidebarRadius: CGFloat = 8
    static let chip: CGFloat = 22
    static let headerTitle: CGFloat = 22
}

extension AppSettings {
    /// The theme's colour for icons and marks: its base, or (for a light base such as Yellow) the deepened streak colour, so it reads on the page.
    var accent: Color { (theme.isLight ? theme.flares[0] : theme.base).color() }
    /// A soft fill of the theme colour, for the chosen row and icon tiles.
    var accentFill: Color { theme.base.color(theme.isLight ? 0.24 : 0.14) }
}

/// A faint wash of the theme colour behind everything, so the glass always has something to catch.
struct NvBackdrop: View {
    @Environment(AppSettings.self) private var settings
    var body: some View {
        ZStack {
            Color.nvBg
            RadialGradient(colors: [settings.theme.base.color(0.08), .clear], center: .topLeading, startRadius: 0, endRadius: 620)
            RadialGradient(colors: [settings.theme.accents[3].color(0.05), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 560)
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
            HStack(alignment: .center, spacing: 12) {
                MacBackButton()
                Text(title).font(.nv(size: Space.headerTitle, weight: .semibold)).tracking(-0.3).lineLimit(1)
                if let subtitle { Text(subtitle).font(.nv(size: 13)).foregroundStyle(Color.nvMuted).lineLimit(1).padding(.top, 3) }
                Spacer(minLength: 16)
                action
            }
            .padding(.horizontal, Space.page).padding(.top, 20).padding(.bottom, 12)
            .frame(maxWidth: Space.column, alignment: .leading).frame(maxWidth: .infinity)

            ScrollView {
                // The sections keep their own breathing room.
                VStack(alignment: .leading, spacing: Space.section) { content }
                    .padding(.horizontal, Space.page).padding(.top, 8).padding(.bottom, 40)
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
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted).padding(.leading, 6) }
            VStack(spacing: 0) { content }
                .nvCard()
            if let footer {
                Text(footer).font(.nv(size: 12)).foregroundStyle(Color.nvMuted).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    /// The card: a solid surface with a hairline edge and a tight, faint shadow, so it reads on a light page as well as a dark one.
    func nvCard(radius: CGFloat = Space.card) -> some View {
        nvSurface(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// A flat surface in any shape: solid fill, hairline edge, and a shadow that stays close to it. (Liquid Glass draws a wide, soft
    /// shadow of its own, which looked spread out around every card and button.)
    func nvSurface<S: InsettableShape>(_ shape: S, fill: Color = .nvCardFill) -> some View {
        self.background(fill, in: shape)
            .overlay(shape.strokeBorder(Color.nvLine, lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 1.5, y: 1)
    }
}

/// A thin line between rows, inset to start under the text.
struct NvDivider: View {
    var inset: CGFloat = 60
    var body: some View { Rectangle().fill(Color.nvLine.opacity(0.7)).frame(height: 1).padding(.leading, inset) }
}

/// A row: a small icon tile, a title, one line of explanation, and whatever goes at the end.
struct NvRow<Trailing: View>: View {
    var symbol: String?
    var title: String
    var detail: String?
    var tint: Color?
    @ViewBuilder var trailing: Trailing
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 14) {
            if let symbol {
                NvIcon(name: symbol, size: 16).foregroundStyle(tint ?? settings.accent)
                    .frame(width: 30, height: 30).background(settings.accentFill, in: .rect(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nv(size: 14, weight: .medium)).foregroundStyle(Color.nvInk)
                if let detail { Text(detail).font(.nv(size: 12.5)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 16)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, Space.row)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension NvRow where Trailing == EmptyView {
    init(symbol: String? = nil, title: String, detail: String? = nil, tint: Color? = nil) {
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
                    Text(label(selection)).font(.nv(size: 13, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down").font(.nv(size: 9, weight: .semibold))
                }
                .foregroundStyle(Color.nvInk).padding(.horizontal, 14).frame(height: 32)
                .nvSurface(Capsule(), fill: .nvControl)
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
        }
    }
}

/// The compact button used inside rows and cards: solid indigo (primary), solid red (danger) or a quiet outlined surface (secondary).
struct NvGlassButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger }
    var kind: Kind = .secondary
    /// Stretches across the space it is given (the "Use Offline" button at the foot of a page), a little taller.
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.nv(size: fullWidth ? 14 : 13, weight: .semibold))
            .foregroundStyle(kind == .secondary ? Color.nvInk : Color.white)
            .padding(.horizontal, 16).frame(maxWidth: fullWidth ? .infinity : nil).frame(height: fullWidth ? 40 : 32)
            .contentShape(.capsule)
        // Solid, not glass: glass picks up nothing from a dark backdrop or from the glass card it sits on, and washes out. These stay
        // crisp on a card, on the bare page, in light and in dark.
        label
            .background {
                switch kind {
                case .primary: Capsule().fill(Color.accent600)
                case .danger: Capsule().fill(Color.nvDanger)
                case .secondary: Capsule().fill(Color.nvControl)
                }
            }
            .overlay {
                if kind == .secondary {
                    Capsule().strokeBorder(Color.nvPanelEdge, lineWidth: 1)
                } else {
                    Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
            .overlay { if configuration.isPressed { Capsule().fill(Color.black.opacity(0.12)) } }
            .shadow(color: kind == .secondary ? .clear : (kind == .danger ? Color.nvDanger : Color.accent600).opacity(0.22), radius: 2, y: 1)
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
                Text(text).font(.nv(size: 13)).foregroundStyle(Color.nvInk.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                if let action { Button(action.0, action: action.1).buttonStyle(.plain).font(.nv(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText) }
            }
            Spacer(minLength: 0)
        }
        
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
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
        .nvSurface(Capsule())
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
            TextEditor(text: $text).font(.nv(size: font)).scrollContentBackground(.hidden)
                .multilineTextAlignment(centered ? .center : .leading).writingToolsBehavior(.disabled)
                .padding(.horizontal, 13).padding(.vertical, 10)
            if text.isEmpty {
                Text(placeholder).font(.nv(size: font)).foregroundStyle(Color.nvMuted.opacity(0.8))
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
            KeyCap(label: d.triggerShort, size: 26, pressed: listening)
            Text(d.enabled ? "\(d.mode == .hold ? "Hold" : "Press") \(d.triggerShort) to dictate" : "Dictation is off")
                .font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted).lineLimit(1)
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
                Image(systemName: "chevron.left").font(.nv(size: 15, weight: .semibold)).frame(width: 34, height: 34).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.nvInk)
            .nvSurface(Circle())
            .keyboardShortcut(.cancelAction)
            .help("Back")
        }
    }
}


// MARK: List language (chips, filter pills, rows)

/// A small label: a coloured dot and a word on a faint tint of the same colour.
struct NvChip: View {
    let label: String
    var color: Color = .nvAccentText
    var dot = true

    var body: some View {
        HStack(spacing: 5) {
            if dot { Circle().fill(color).frame(width: 6, height: 6) }
            Text(label).font(.nv(size: 12, weight: .medium)).foregroundStyle(Color.nvInk.opacity(0.85)).lineLimit(1)
        }
        .padding(.horizontal, 8).frame(height: Space.chip)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 6))
    }
}

/// Filter pills: one soft track, the chosen segment a white pill with a hairline, a muted count after each name.
struct NvSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String
    var count: ((Value) -> Int?)?
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                Button { withAnimation(.smooth(duration: 0.2)) { selection = o } } label: {
                    HStack(spacing: 5) {
                        Text(label(o)).font(.nv(size: 13, weight: on ? .medium : .regular))
                        if let n = count?(o) { Text("\(n)").font(.nv(size: 12)).foregroundStyle(Color.nvMuted) }
                    }
                    .foregroundStyle(on ? Color.nvInk : Color.nvMuted)
                    .padding(.horizontal, 12).frame(height: 28)
                    .background {
                        if on {
                            Capsule().fill(Color.nvBg).overlay(Capsule().strokeBorder(Color.nvLine.opacity(0.9), lineWidth: 1))
                                .matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.nvControl, in: .capsule)
    }
}

/// A muted heading above a group of list rows ("Today", "Yesterday").
struct NvSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.nv(size: 13, weight: .medium)).foregroundStyle(Color.nvMuted)
            .padding(.horizontal, 12).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A line of a list with no card or divider around it: a soft tint on hover, full width, rounded.
struct NvListRow<Content: View>: View {
    var height: CGFloat = Space.rowHeight
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, 12).frame(minHeight: height)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover ? Color.nvControl : Color.clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
            .onHover { hover = $0 }
            .animation(.smooth(duration: 0.12), value: hover)
    }
}


/// A row that is one choice of several: a title, an optional line, and a round mark that fills when it is the one chosen.
struct NvChoiceRow: View {
    @Environment(AppSettings.self) private var settings
    var symbol: String?
    let title: String
    var detail: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            NvRow(symbol: symbol, title: title, detail: detail) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.nv(size: 18)).foregroundStyle(selected ? settings.accent : Color.nvMuted.opacity(0.55))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A row that opens another page: the title, what is set now, and a chevron.
struct NvLinkRow: View {
    var symbol: String?
    let title: String
    var value: String?

    var body: some View {
        NvRow(symbol: symbol, title: title) {
            HStack(spacing: 8) {
                if let value { Text(value).font(.nv(size: 13)).foregroundStyle(Color.nvMuted) }
                Image(systemName: "chevron.right").font(.nv(size: 11, weight: .semibold)).foregroundStyle(Color.nvMuted)
            }
        }
        .contentShape(.rect)
    }
}


/// The line at the foot of a service page that says it is the one in use: a glass capsule with a tick.
struct NvUseBar: View {
    let text: String
    var symbol = "checkmark.circle.fill"
    var tint: Color = .nvAccentText

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.nv(size: 14, weight: .semibold)).foregroundStyle(tint)
            .frame(maxWidth: .infinity).frame(height: 40)
            .nvSurface(Capsule())
    }
}


/// The full-width button at the foot of a service page: "Use Offline", "Use Sarvam".
struct NvUseButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        // The glass is drawn by the button's own style, so the press goes to the button, not to a glass layer laid over it.
        Button(title, action: action).buttonStyle(NvGlassButtonStyle(kind: .primary, fullWidth: true))
    }
}


/// The one layout every Mac pop-up uses: a title, some text, and the buttons at the bottom right. As tall as its content, never more.
struct NvSheet<Content: View, Actions: View>: View {
    let title: String
    var width: CGFloat = 400
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.nv(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
            content.font(.nv(size: 13)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                actions
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: width)
        .background(Color.nvBg)
    }
}
