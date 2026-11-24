import SwiftUI

// MARK: Entrance motion

/// Fades, rises and unblurs a piece of a screen into place. Staggering `delay` across the pieces of a step gives the
/// title-then-content rhythm. With Reduce Motion on, things simply appear.
struct Entrance: ViewModifier {
    let delay: Double
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .opacity(on || reduce ? 1 : 0)
            .offset(y: on || reduce ? 0 : 16)
            .blur(radius: on || reduce ? 0 : 6)
            .onAppear { withAnimation(.smooth(duration: 0.65).delay(delay)) { on = true } }
    }
}

extension View {
    func entrance(_ delay: Double = 0) -> some View { modifier(Entrance(delay: delay)) }
}

private let successGreen = Color(red: 0x12 / 255, green: 0xB7 / 255, blue: 0x6A / 255)

