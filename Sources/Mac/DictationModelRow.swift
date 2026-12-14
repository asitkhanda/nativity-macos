import SwiftUI

/// The English dictation model, as a row in Voice typing › Clean-up: whether it is on this Mac, and the buttons to get, update or
/// remove it. Nativity downloads it by itself on a Mac without Apple Intelligence (`BackgroundModels.syncExperimental`), so
/// these are for checking on it, updating it, or taking it off to free the space.
struct DictationModelRow: View {
    private let pack = FeaturePack.writer
    private let store = PackStore.shared
    private let network = NetworkStatus.shared
    @State private var confirmGet = false
    @State private var confirmRemove = false

    var body: some View {
        let state = store.state(pack)
        VStack(spacing: 0) {
            NvRow(symbol: pack.isInstalled ? "checkmark.seal" : "arrow.down.circle",
                  title: "English dictation model · about \(pack.approximateMB) MB", detail: detail(state)) { actions(state) }
            if case .downloading(let fraction) = state {
                ProgressView(value: fraction).accessibilityLabel("Downloading \(pack.title)")
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .confirmationDialog("Download \(pack.title)?", isPresented: $confirmGet, titleVisibility: .visible) {
            Button("Download \(pack.approximateMB) MB") { store.get(pack) }
        } message: {
            Text(network.metered ? "You are on mobile data, so this will use about \(pack.approximateMB) MB of it." : "It is about \(pack.approximateMB) MB. Keep Nativity open until it finishes.")
        }
        .confirmationDialog("Remove \(pack.title)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { store.remove(pack) }
        } message: {
            Text("This frees about \(pack.approximateMB) MB. Without it, removing ums uses Apple Intelligence where your Mac has it.")
        }
        .task { await PackStore.shared.refreshLatest() }
    }

    private func detail(_ state: PackStore.State) -> String {
        switch state {
        case .downloading(let f): return "Downloading… \(Int(f * 100))%"
        case .failed(let message): return message
        case .idle:
            let apple = AppleModel.status.available
            if pack.isInstalled {
                return store.updateAvailable(pack) ? "On this Mac. A newer version is available."
                    : "On this Mac. Removes ums and false starts from English dictation, quicker than Apple Intelligence."
            }
            if apple { return "Not downloaded. Your Mac uses Apple Intelligence. This model is quicker on longer dictations and applies spoken corrections (\"Tuesday, no, Wednesday\") better." }
            return network.online ? "Downloads by itself when your Mac is on Wi-Fi." : "Not on this Mac yet. Connect to the internet to get it."
        }
    }

    @ViewBuilder private func actions(_ state: PackStore.State) -> some View {
        HStack(spacing: 8) {
            switch state {
            case .downloading:
                Button("Cancel") { store.cancel(pack) }.buttonStyle(.glass(.secondary))
            case .failed:
                Button("Retry") { confirmGet = true }.buttonStyle(.glass(.primary))
            case .idle:
                if pack.isInstalled {
                    if store.updateAvailable(pack) { Button("Update") { confirmGet = true }.buttonStyle(.glass(.primary)).disabled(!network.online) }
                    Button("Remove") { confirmRemove = true }.buttonStyle(.glass(.secondary))
                } else {
                    Button("Get") { confirmGet = true }.buttonStyle(.glass(.primary)).disabled(!network.online)
                }
            }
        }
    }
}
