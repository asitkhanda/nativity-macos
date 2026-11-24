import AppKit
import SwiftUI

/// When a permission's list in System Settings does not show Nativity, this small window floats beside it with Nativity's icon
/// to drag into the list, the way Granola does. Dropping the app on the list adds it, and then it only needs switching on.
@MainActor
final class PermissionDragHelper {
    static let shared = PermissionDragHelper()
    private var panel: FloatingPanel<DragHelperView>?

    func show(for kind: MacPermissions.Kind) {
        if panel == nil {
            panel = FloatingPanel(size: NSSize(width: 420, height: 92), anchor: .bottomCenter(inset: 60), clickThrough: false, movable: true,
                                  content: DragHelperView(kind: kind, close: { [weak self] in self?.hide() }))
        }
        panel?.show()
    }

    func hide() { panel?.hide() }
}

private struct DragHelperView: View {
    let kind: MacPermissions.Kind
    let close: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                .onDrag {
                    NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider(object: Bundle.main.bundleURL as NSURL)
                } preview: {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                }
                .help("Drag into the list")
            VStack(alignment: .leading, spacing: 2) {
                Text("Not in the list? Drag me in.").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.nvInk)
                Text("Drop Nativity on the \(kind.title) list in System Settings, then switch it on.")
                    .font(.system(size: 12)).foregroundStyle(Color.nvMuted).fixedSize(horizontal: false, vertical: true)
            }
            Button("Done", action: close).buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.nvAccentText)
        }
        .padding(14).frame(width: 420, height: 78)
        .nvGlassEffect(.regular, in: .rect(cornerRadius: 22))
        .frame(width: 420, height: 92)
    }
}
