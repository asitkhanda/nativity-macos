import SwiftUI

/// Confirmation sheet shown before the transcript is erased.
struct ClearSheet: View {
    @Environment(Transcriber.self) private var tr
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    var body: some View {
        #if os(macOS)
        NvSheet(title: "Clear this transcript?") {
            Text(settings.saveTranscripts
                 ? "This only clears the screen. Each recording is saved when it ends, and you can read it later with the Saved button on this page."
                 : "All the text on screen will be removed. This can't be undone. To keep it, select it and copy it first.")
        } actions: {
            Button("Keep it") { dismiss() }.buttonStyle(.glass(.secondary)).keyboardShortcut(.cancelAction)
            Button("Clear transcript") { tr.clear(); dismiss() }.buttonStyle(.glass(.danger)).keyboardShortcut(.defaultAction)
        }
        #else
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Clear this transcript?").font(.nv(size: 24, weight: .heavy)).tracking(-0.4)
                if settings.saveTranscripts {
                    Text("This only clears the screen. Each recording is saved when it ends, and you can read it later with the Saved button.")
                        .font(.nv(size: 16)).foregroundStyle(Color.nvMuted)
                } else {
                    Text("All the text on screen will be removed. This can't be undone. To keep it, press and hold the text, select it and copy it first.")
                        .font(.nv(size: 16)).foregroundStyle(Color.nvMuted)
                }
            }
            VStack(spacing: 10) {
                NvButton(title: "Clear transcript", kind: .danger) { tr.clear(); dismiss() }
                NvButton(title: "Keep it", kind: .tint) { dismiss() }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .presentationDetents([.height(320)])
        .presentationSizing(.form)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        #endif
    }
}

/// "Saved · View", shown for a few seconds after a recording was kept.
struct SavedToast: View {
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text("Saved").font(.nv(size: 16, weight: .semibold)).foregroundStyle(Color.nvInk)
            Button(action: open) {
                Text("View").font(.nv(size: 16, weight: .semibold)).foregroundStyle(Color.nvAccentText).padding(.leading, 6)
            }
            .accessibilityLabel("View the saved transcript")
        }
        .padding(.horizontal, 18).frame(height: 46)
        .nvGlassEffect(.regular.interactive(), in: .capsule)
        .accessibilityElement(children: .contain)
    }
}

struct MicDeniedView: View {
    @Environment(\.dismiss) private var dismiss
    private let steps = ["Open the app's settings", "Tap Microphone", "Turn it on for Nativity"]

    var body: some View {
        #if os(macOS)
        NvSheet(title: "The microphone is off", width: 420) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Without it Nativity can't hear speech. Turn it on in System Settings, then come back.")
                ForEach(Array(["Open System Settings", "Choose Privacy & Security, then Microphone", "Turn it on for Nativity"].enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.nv(size: 12, weight: .bold)).foregroundStyle(Color.nvAccentText)
                            .frame(width: 22, height: 22).background(Color.nvTint, in: .circle)
                        Text(s).foregroundStyle(Color.nvInk)
                    }
                }
            }
        } actions: {
            Button("Try again") { dismiss() }.buttonStyle(.glass(.secondary)).keyboardShortcut(.cancelAction)
            Button("Open System Settings") { Platform.openMicrophoneSettings() }.buttonStyle(.glass(.primary)).keyboardShortcut(.defaultAction)
        }
        #else
        VStack(spacing: 28) {
            Spacer()
            KIcon(icon: .micOff, size: 76)
                .frame(width: 120, height: 120)
                .background(Color.nvControl, in: .circle)
                .overlay(Circle().stroke(Color.nvSurface, lineWidth: 14))
            StepHeader(title: "The microphone is off", subtitle: "Without it the app can't hear speech. Turn it on in \(Platform.settingsPhrase), then come back.", center: true)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 14) {
                        Text("\(i + 1)").font(.nv(size: 14, weight: .bold)).foregroundStyle(Color.nvAccentText)
                            .frame(width: 28, height: 28).background(Color.nvTint, in: .circle)
                        Text(s).font(.nv(size: 16))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
            VStack(spacing: 8) {
                NvButton(title: "Open \(Platform.settingsName)") {
                    Platform.openMicrophoneSettings()
                }
                NvButton(title: "Try again", kind: .text) { dismiss() }
            }
        }
        .padding(24)
        .readableWidth(560)
        .background(Color.nvBg)
        #endif
    }
}
