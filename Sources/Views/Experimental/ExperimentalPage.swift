import SwiftUI

/// Settings, Experimental: what is still being tested. Right now the Mac has nothing here: the dictation model moved to Voice typing,
/// and translation, summaries, language hints and speaker labels are in the iOS and Android apps (the Mac is dictation only). The page
/// stays, with a picture, so the next thing to try has a place to appear.
struct ExperimentalPage: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                FlaskArt()
                VStack(spacing: 8) {
                    Text("Nothing to try right now").font(.nv(size: 21, weight: .semibold)).foregroundStyle(Color.nvInk)
                    Text("When there is something new to test, it will show up here, switched off until you turn it on.")
                        .font(.nv(size: 14)).foregroundStyle(Color.nvMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 360)
                }
            }
            .padding(.horizontal, Space.page).padding(.bottom, 56)
            .frame(maxWidth: .infinity)
            // Fills the page, so the picture sits in the middle of it; the page scrolls if the window is very short.
            .containerRelativeFrame(.vertical, alignment: .center)
        }
        .settingsListStyle()
        .macPage("Experimental")
    }
}
