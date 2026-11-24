import AppKit
import SwiftUI

/// A small window that floats above every app without taking the keyboard from the one you are typing in: the dictation
/// pill, the live-meeting pill and the "call detected" prompt are all one of these.
@MainActor
final class FloatingPanel<Content: View> {
    enum Anchor { case bottomCenter(inset: CGFloat), topRight(inset: CGFloat), rightMiddle(inset: CGFloat) }

    private let panel: NSPanel
    private let anchor: Anchor
    private var size: NSSize
    private var hideTask: Task<Void, Never>?

    init(size: NSSize, anchor: Anchor, clickThrough: Bool, movable: Bool = false, content: Content) {
        self.size = size
        self.anchor = anchor
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = clickThrough
        panel.isMovableByWindowBackground = movable
        panel.animationBehavior = .none
        let host = FirstMouseHostingView(rootView: content)
        host.sizingOptions = []
        panel.contentView = host
    }

    var isVisible: Bool { panel.isVisible }

    /// Changes the window's size (kept on its anchor) and whether it takes clicks. Keep it no bigger than what is drawn while it
    /// takes clicks, because a clickable window blocks the app behind it.
    func configure(size new: NSSize, interactive: Bool) {
        panel.ignoresMouseEvents = !interactive
        guard new != size else { return }
        size = new
        panel.setContentSize(new)
        if panel.isVisible { panel.setFrameOrigin(origin(on: panel.screen ?? Self.activeScreen())) }
    }

    /// Draws the window once, invisibly, so the first real use does not stall while its views and shaders are first built.
    func prewarm() {
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.setFrameOrigin(origin(on: Self.activeScreen()))
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [panel] in
            panel.orderOut(nil)
            panel.alphaValue = 1
        }
    }

    func show(on screen: NSScreen? = nil) {
        hideTask?.cancel()
        panel.alphaValue = 1
        let target = screen ?? Self.activeScreen()
        if !panel.isVisible { panel.setFrameOrigin(origin(on: target)) }
        panel.orderFrontRegardless()
    }

    func hide(after delay: Double = 0) {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private func origin(on screen: NSScreen) -> NSPoint {
        let f = screen.visibleFrame
        switch anchor {
        case .bottomCenter(let inset): return NSPoint(x: f.midX - size.width / 2, y: f.minY + inset)
        case .topRight(let inset): return NSPoint(x: f.maxX - size.width - inset, y: f.maxY - size.height - inset)
        case .rightMiddle(let inset): return NSPoint(x: f.maxX - size.width - inset, y: f.midY - size.height / 2)
        }
    }

    /// The screen the person is working on: the one the pointer is on.
    static func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

/// A floating window that is not the active one would use its first click only to come forward. This one does what was clicked at
/// once, so a button in the pill (such as the close button) works the first time you press it, with no change of the active app.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
