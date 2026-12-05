import SwiftUI

/// Settings, Support the app: optional one-time gifts. Nothing is unlocked by them.
struct SupportPage: View {
    private let store = SupportStore.shared

    var body: some View {
        @Bindable var store = store
        content(store: store)
            .alert("Thank you", isPresented: $store.thanked) {
                Button("You're welcome") {}
            } message: {
                Text("Your support means a lot and helps keep Nativity going.")
            }
            .alert("Purchase", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.problem ?? "")
            }
            .task { await store.loadProducts() }
    }

    @ViewBuilder private func content(store: SupportStore) -> some View {
        #if os(macOS)
        NvPage(title: "Support the app") {
            Text("Nativity is free, and every feature stays free. If it helps you, you can say thanks with a one-time gift. It is entirely optional and unlocks nothing.")
                .font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.horizontal, 4)
            switch store.load {
            case .loading:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
            case .unavailable:
                VStack(spacing: 12) {
                    Text("Gifts are not available right now. Check your connection and try again.").font(.nv(size: 13)).foregroundStyle(Color.nvMuted)
                    Button("Try again") { Task { await store.loadProducts() } }.buttonStyle(.glass(.secondary))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 30)
            case .ready:
                NvSection(footer: "Prices are shown in your own currency by the App Store.") {
                    ForEach(Array(SupportStore.tips.enumerated()), id: \.element.id) { i, tip in
                        if i > 0 { NvDivider(inset: 16) }
                        TipRow(tip: tip)
                    }
                }
            }
        }
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Nativity is free, and every feature stays free. If it helps you, you can say thanks with a one-time gift. It is entirely optional and unlocks nothing.")
                    .font(.nv(size: 15)).foregroundStyle(Color.nvMuted)
                    .padding(.horizontal, 4)

                switch store.load {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                case .unavailable:
                    VStack(spacing: 12) {
                        Text("Gifts are not available right now. Check your connection and try again.")
                            .font(.nv(size: 15)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                        Button("Try again") { Task { await store.loadProducts() } }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
                case .ready:
                    NvGlassContainer(spacing: 12) {
                        VStack(spacing: 12) {
                            ForEach(SupportStore.tips) { tip in TipRow(tip: tip) }
                        }
                    }
                    Text("Prices are shown in your own currency by the App Store.")
                        .font(.nv(size: 13)).foregroundStyle(Color.nvMuted).padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
            .frame(maxWidth: Platform.contentWidth).frame(maxWidth: .infinity)
        }
        .background(Color.groupedBackground.ignoresSafeArea())
        .macPage("Support the app")
        #endif
    }
}

private struct TipRow: View {
    let tip: SupportTip
    private let store = SupportStore.shared

    var body: some View {
        #if os(macOS)
        HStack(spacing: 12) {
            KIcon(icon: tip.icon, size: 52, active: store.buying == tip.id)
            Text(tip.title).font(.nv(size: 14, weight: .medium)).foregroundStyle(Color.nvInk)
            Spacer(minLength: 8)
            Button {
                Task { await store.buy(tip) }
            } label: {
                if store.buying == tip.id { ProgressView().controlSize(.small).frame(minWidth: 44) }
                else { Text(store.price(of: tip)).frame(minWidth: 44) }
            }
            .buttonStyle(.glass(.primary))
            .disabled(store.buying != nil || !store.canBuy(tip))
            .accessibilityLabel("\(tip.title), \(store.price(of: tip))")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        HStack(spacing: 14) {
            KIcon(icon: tip.icon, size: 52, active: store.buying == tip.id)
            Text(tip.title).font(.nv(size: 17, weight: .semibold)).foregroundStyle(Color.nvInk)
            Spacer(minLength: 8)
            Button {
                Task { await store.buy(tip) }
            } label: {
                if store.buying == tip.id { ProgressView().frame(minWidth: 56) }
                else { Text(store.price(of: tip)).font(.nv(size: 15, weight: .semibold)).frame(minWidth: 56) }
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(store.buying != nil || !store.canBuy(tip))
            .accessibilityLabel("\(tip.title), \(store.price(of: tip))")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nvGlassEffect(.regular, in: .rect(cornerRadius: 28))
        #endif
    }
}
