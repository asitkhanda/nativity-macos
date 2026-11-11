import SwiftUI

struct KeyView: View {
    @Environment(AppSettings.self) private var settings
    let provider: Provider
    let showProgress: Bool
    let onContinue: () -> Void
    @State private var value = ""
    @State private var show = false
    @FocusState private var focused: Bool

    private var ok: Bool { value.trimmingCharacters(in: .whitespaces).count >= 8 }

    var body: some View {
        StepFrame(step: 2, showProgress: showProgress) {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text(provider.letter).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(Color.accent600, in: .circle)
                        Text("\(provider.name) · \(provider.count) languages").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.nvMuted)
                    }
                    StepHeader(title: "Add your \(provider.name) key", subtitle: "Paste the API key from your \(provider.name) dashboard.")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(provider.name) API key").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.nvMuted)
                    HStack(spacing: 8) {
                        Group {
                            if show { TextField("Paste your API key", text: $value) } else { SecureField("Paste your API key", text: $value) }
                        }
                        .focused($focused)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                        .textContentType(.none)
                        .font(.system(size: 17))
                        if ok {
                            Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                                .frame(width: 28, height: 28).background(Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255), in: .circle)
                                .transition(.scale.combined(with: .opacity))
                        }
                        Button { show.toggle() } label: {
                            Image(systemName: show ? "eye.slash" : "eye").foregroundStyle(Color.nvMuted).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(show ? "Hide key" : "Show key")
                    }
                    .padding(.leading, 18).padding(.trailing, 8).frame(height: 60)
                    .background(Color.nvSurface, in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.accent600, lineWidth: 2))
                    .animation(.smooth(duration: 0.25), value: ok)
                    Label("Stored only on this \(Platform.device), in secure storage.", systemImage: "lock.fill")
                        .font(.system(size: 14)).foregroundStyle(Color.nvMuted)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Link("Where do I find my key?", destination: provider.docs)
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.nvAccentText).frame(height: 44)
                }
            }
            .padding(.top, 20)
        } footer: {
            NvButton(title: showProgress ? "Continue" : "Save") {
                settings.setKey(provider, value)
                onContinue()
            }
            .disabled(!ok)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { value = settings.key(provider) }
    }
}
