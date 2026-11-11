import AVFoundation
import SwiftUI

enum OnbStep: Hashable { case language, tryIt, hand, done }

/// The first-run flow: pick your language, let the phone get it ready, say a sentence and watch it appear, then a couple of
/// small choices. Each step is a pushed screen, so the system gives us the back swipe and keyboard handling.
///
/// Nobody picks a service or a model here. Offline is the default, and the model that suits the language is chosen for them.
/// Services that need an API key live in Settings.
struct OnboardingFlow: View {
    @Environment(AppSettings.self) private var settings
    @State private var path: [OnbStep] = []

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView { path.append(.language) }
                .navigationDestination(for: OnbStep.self) { step in
                    switch step {
                    case .language: LanguageStep { path.append(.tryIt) }
                    case .tryIt:
                        #if os(macOS)
                        TryItStep { path.append(.done) }
                        #else
                        TryItStep { path.append(.hand) }
                        #endif
                    case .hand: HandStep { path.append(.done) }
                    case .done: DoneStep()
                    }
                }
        }
    }
}

/// Shared chrome for onboarding steps: the progress bars in the title area and the footer pinned above the keyboard.
struct StepFrame<Content: View, Footer: View>: View {
    let step: Int
    let showProgress: Bool
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        content
            .padding(.horizontal, 24)
            .readableWidth()
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.nvBg)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) { footer }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                    .readableWidth()
                    .background(Color.nvBg)
            }
            .inlineNavTitle()
            .toolbar { if showProgress { ToolbarItem(placement: .principal) { StepProgress(step: step) } } }
    }
}

// MARK: Welcome

struct WelcomeView: View {
    let next: () -> Void
    @State private var start = Date()
    @State private var appeared = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        GeometryReader { geo in
            // The hero art grows on larger screens, but only as far as the height allows, so landscape still fits.
            let grow = sizeClass == .regular ? min(1.4, max(1, (geo.size.height - 520) / 250)) : 1
            ZStack(alignment: .top) {
                Color.nvBg.ignoresSafeArea()
                FloatingWords(start: start, height: geo.size.height * 0.5)
                VStack(spacing: 0) {
                    Spacer()
                    IndiaHero()
                        // The map takes up the top half of the screen, as large as the width allows.
                        .frame(maxWidth: .infinity).frame(height: geo.size.height * 0.5)
                        .offset(y: appeared ? -48 : -28).opacity(appeared ? 1 : 0)
                    LetterRibbon(start: start)
                        .padding(.top, 4)
                        .opacity(appeared ? 1 : 0)
                    VStack(spacing: 14) {
                        Text("Your voice, in every Indian language.").font(.system(size: 34, weight: .heavy)).tracking(-1).multilineTextAlignment(.center)
                        Text("Live transcription for more than 60 Indian languages, as people speak.").font(.system(size: 17)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center)
                    }
                    .padding(.top, 12)
                    .offset(y: appeared ? 0 : 16).opacity(appeared ? 1 : 0)
                    Spacer()
                    NvButton(title: "Get started", action: next)
                        .opacity(appeared ? 1 : 0)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
                .readableWidth(600)
            }
        }
        .onAppear { withAnimation(.smooth(duration: 0.7)) { appeared = true } }
    }
}

