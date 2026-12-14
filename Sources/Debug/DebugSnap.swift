#if DEBUG
import SwiftUI
#if canImport(UIKit)
import UIKit

/// Saves a picture of the app's own window into Documents, so a screen can be checked on a real device where no screenshot
/// tool reaches. Used by the `-snap` launch argument.
enum DebugSnap {
    @MainActor static func take(_ name: String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard let data = image.pngData(), let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? data.write(to: docs.appendingPathComponent("snap-\(name).png"))
        print("SNAP \(name) \(Int(window.bounds.width))x\(Int(window.bounds.height))")
    }
}
#else
import AppKit

enum DebugSnap {
    @MainActor static func take(_ name: String) {
        let dir = CommandLine.arguments.firstIndex(of: "-snapout").map { URL(fileURLWithPath: CommandLine.arguments[$0 + 1]) }
        guard let view = (NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible))?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]), let docs = dir ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? data.write(to: docs.appendingPathComponent("snap-\(name).png"))
        print("SNAP \(name) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
#endif
#endif
