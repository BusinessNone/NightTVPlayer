import SwiftUI

/// Sizes that differ between a TV across the room and a phone in bed.
enum Metrics {
#if os(tvOS)
    static let screenPadding: CGFloat = 80
    static let sectionSpacing: CGFloat = 48
    static let itemSpacing: CGFloat = 32
    static let userTile: CGFloat = 260
    static let userIcon: CGFloat = 80
    static let signInCode: CGFloat = 160
    static let signInKerning: CGFloat = 24
    static let rowSpacing: CGFloat = 32
#else
    static let screenPadding: CGFloat = 24
    static let sectionSpacing: CGFloat = 24
    static let itemSpacing: CGFloat = 16
    static let userTile: CGFloat = 120
    static let userIcon: CGFloat = 44
    static let signInCode: CGFloat = 64
    static let signInKerning: CGFloat = 8
    static let rowSpacing: CGFloat = 16
#endif

    /// How to leave an error or end-of-night message.
#if os(tvOS)
    static let backHint = "Press Menu to go back."
#else
    static let backHint = "Tap the screen, then the back arrow."
#endif
}

extension View {
    /// The lifted, focusable card on tvOS; a plain tappable button on iOS.
    @ViewBuilder
    func nightCardStyle() -> some View {
#if os(tvOS)
        buttonStyle(.card)
#else
        buttonStyle(.plain)
#endif
    }

    /// The Siri Remote's Menu/Back button. iOS has none, so screens there show their own
    /// back or Done button instead.
    @ViewBuilder
    func onMenuButton(_ action: @escaping () -> Void) -> some View {
#if os(tvOS)
        onExitCommand(perform: action)
#else
        self
#endif
    }
}
