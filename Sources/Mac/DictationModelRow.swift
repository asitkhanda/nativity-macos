import SwiftUI

/// A model pack (the English dictation model, or the English speech model), as a row: whether it is on this Mac, and the buttons to get,
/// update or remove it. Nativity downloads both by itself (`BackgroundModels.syncPacks`), so these are for checking on them, updating
/// them, or taking one off to free the space.
struct DictationModelRow: View {
    var pack: FeaturePack = .writer
    private let store = PackStore.shared
    private let network = NetworkStatus.shared
    @State private var confirmGet = false
    @State private var confirmRemove = false

    var body: some View {
        let state = store.state(pack)
        VStack(spacing: 0) {
            NvRow(symbol: pack.isInstalled ? "checkmark.seal" : "arrow.down.circle",
                  title: "\(pack.title) · about \(pack.approximateMB) MB", detail: detail(state)) { actions(state) }
            if case .downloading(let fraction) = state {
                ProgressView(value: fraction).accessibilityLabel("Downloading \(pack.title)")
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .confirmationDialog("Download \(pack.title)?", isPresented: $confirmGet, titleVisibility: .visible) {
            Button("Download \(pack.approximateMB) MB") { BackgroundModels.shared.notePackWanted(pack); store.get(pack) }
        } message: {
            Text(network.metered ? "You are on mobile data, so this will use about \(pack.approximateMB) MB of it." : "It is about \(pack.approximateMB) MB. Keep Nativity open until it finishes.")
        }
        .confirmationDialog("Remove \(pack.title)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { BackgroundModels.shared.notePackRemoved(pack); store.remove(pack) }
        } message: {
            Text(pack.isEnglishSpeech
                 ? "This frees about \(pack.approximateMB) MB. Without it, English dictation uses Apple's speech model where your Mac has it, and Parakeet otherwise."
                 : "This frees about \(pack.approximateMB) MB. Without it, removing ums uses Apple Intelligence where your Mac has it.")
        }
        .task { await PackStore.shared.refreshLatest() }
    }

    private func detail(_ state: PackStore.State) -> String {
        switch state {
        case .downloading(let f): return "Downloading… \(Int(f * 100))%"
        case .failed(let message): return message
        case .idle:
            if pack == .parakeet {
                if pack.isInstalled { return store.updateAvailable(pack) ? "On this Mac. A newer version is available." : "On this Mac. Reads your English dictation, on the Neural Engine." }
                return network.online ? "Downloads when you choose Parakeet and your Mac is on Wi-Fi." : "Not on this Mac yet. Connect to the internet to get it."
            }
            if pack == .cohere {
                if pack.isInstalled { return store.updateAvailable(pack) ? "On this Mac. A newer version is available." : "On this Mac. Reads your English dictation, on the Neural Engine." }
                return network.online ? "Downloads by itself when your Mac is on Wi-Fi. Until then Apple's speech model reads your English where your Mac has it." : "Not on this Mac yet. Connect to the internet to get it."
            }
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
