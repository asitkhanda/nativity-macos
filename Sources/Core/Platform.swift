import SwiftUI
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
import IOKit.pwr_mgt
typealias PlatformImage = NSImage
#endif

/// The few places where iOS and macOS differ, so the rest of the app reads the same on both.
enum Platform {
    /// Puts text on the system pasteboard.
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// Opens the system's microphone privacy settings.
    static func openMicrophoneSettings() {
        #if canImport(UIKit)
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") { NSWorkspace.shared.open(url) }
        #endif
    }

    /// Keeps the screen (iOS) or the whole Mac (macOS) from sleeping while a recording or a download is running.
    @MainActor static func keepAwake(_ on: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = on
        #else
        KeepAwake.set(on)
        #endif
    }
}

#if !canImport(UIKit)
@MainActor private enum KeepAwake {
    private static var assertion: IOPMAssertionID = 0
    private static var held = false
    static func set(_ on: Bool) {
        if on, !held {
            held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "Nativity is listening or downloading" as CFString, &assertion) == kIOReturnSuccess
        } else if !on, held {
            IOPMAssertionRelease(assertion)
            held = false
        }
    }
}
#endif

/// A colour that is `light` in the light appearance and `dark` in the dark one.
func dynamicColor(light: UInt32, dark: UInt32) -> Color {
    func comps(_ hex: UInt32) -> (CGFloat, CGFloat, CGFloat) { (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255) }
    #if canImport(UIKit)
    func ui(_ hex: UInt32) -> UIColor { let c = comps(hex); return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1) }
    return Color(UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    #else
    func ns(_ hex: UInt32) -> NSColor { let c = comps(hex); return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) }
    return Color(NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? ns(dark) : ns(light) })
    #endif
}

extension View {
    /// A small inline navigation title on iOS; macOS has no such setting.
    @ViewBuilder func inlineNavTitle() -> some View {
        #if canImport(UIKit)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder func largeNavTitle() -> some View {
        #if canImport(UIKit)
        navigationBarTitleDisplayMode(.large)
        #else
        self
        #endif
    }

    /// Full screen on iOS, a sheet on macOS.
    @ViewBuilder func fullScreenOrSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if canImport(UIKit)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}

extension Color {
    static var groupedBackground: Color {
        #if canImport(UIKit)
        Color(.systemGroupedBackground)
        #else
        Color.nvBg
        #endif
    }
}

extension ToolbarItemPlacement {
    static var leadingBar: ToolbarItemPlacement {
        #if canImport(UIKit)
        .topBarLeading
        #else
        .navigation
        #endif
    }
    static var trailingBar: ToolbarItemPlacement {
        #if canImport(UIKit)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }
}

extension PlatformImage {
    /// A named asset as a bitmap, with its scale.
    static func strip(named name: String) -> (CGImage, CGFloat)? {
        #if canImport(UIKit)
        guard let image = UIImage(named: name), let cg = image.cgImage else { return nil }
        return (cg, image.scale)
        #else
        guard let image = NSImage(named: name), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // Assets are @2x or @3x; the strip's point size tells which.
        let scale = image.size.width > 0 ? CGFloat(cg.width) / image.size.width : 1
        return (cg, scale)
        #endif
    }

    static func make(_ cg: CGImage, scale: CGFloat) -> PlatformImage {
        #if canImport(UIKit)
        UIImage(cgImage: cg, scale: scale, orientation: .up)
        #else
        NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
        #endif
    }
}

extension Image {
    init(platform image: PlatformImage) {
        #if canImport(UIKit)
        self.init(uiImage: image)
        #else
        self.init(nsImage: image)
        #endif
    }
}

extension View {
    @ViewBuilder func hideNavBar() -> some View {
        #if canImport(UIKit)
        toolbar(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }
}

extension View {
    @ViewBuilder func noAutocapitalization() -> some View {
        #if canImport(UIKit)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    /// A search field that is always shown: in the navigation bar on iOS, in the toolbar on macOS.
    @ViewBuilder func searchableAlways(text: Binding<String>, prompt: String) -> some View {
        #if canImport(UIKit)
        searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
        searchable(text: text, placement: .toolbar, prompt: prompt)
        #endif
    }
}

extension Color {
    static var platformBackground: Color {
        #if canImport(UIKit)
        Color(.systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

extension Platform {
    /// What the device is called in the app's own words.
    static var device: String {
        #if canImport(UIKit)
        "phone"
        #else
        "Mac"
        #endif
    }
    static var settingsName: String {
        #if canImport(UIKit)
        "phone settings"
        #else
        "System Settings"
        #endif
    }
    static var settingsPhrase: String {
        #if canImport(UIKit)
        "your phone's settings"
        #else
        "System Settings"
        #endif
    }
    /// Whether the device can be on a metered mobile connection.
    static let hasMobileData: Bool = {
        #if canImport(UIKit)
        true
        #else
        false
        #endif
    }()
}

extension View {
    /// Settings pages: iOS keeps its inset look; macOS uses grouped forms at a readable width.
    @ViewBuilder func settingsListStyle() -> some View {
        #if canImport(UIKit)
        self
        #else
        formStyle(.grouped).scrollContentBackground(.hidden).buttonStyle(.plain).frame(maxWidth: Platform.contentWidth).frame(maxWidth: .infinity).background(Color.nvBg.ignoresSafeArea())
        #endif
    }
}

extension Platform {
    /// The one column width every settings page shares on the Mac.
    static let contentWidth: CGFloat = 760
}

extension View {
    /// Rows drawn on Liquid Glass, as the Settings tiles are. macOS only; iOS keeps its inset rows.
    @ViewBuilder func glassRows() -> some View {
        #if os(macOS)
        self
        #else
        self
        #endif
    }
}

extension Color {
    /// A neutral raised surface for settings rows, close to the grey the glass cards show on the page background.
    static let nvCard = dynamicColor(light: 0xF0F0F4, dark: 0x1F1F26)
}

/// A list that is a plain List on iOS and a grouped Form on macOS, so its rows sit in the same cards as the other settings pages.
struct PlatformList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if canImport(UIKit)
        List { content }
        #else
        Form { content }
        #endif
    }
}

extension View {
    /// On a Mac, glass buttons need a visible surface of their own: clear glass on a white window all but disappears.
    @ViewBuilder func macSurface<S: InsettableShape>(_ shape: S) -> some View {
        #if os(macOS)
        background(Color.nvControl, in: shape).overlay(shape.strokeBorder(Color.nvLine, lineWidth: 1))
        #else
        self
        #endif
    }
}
