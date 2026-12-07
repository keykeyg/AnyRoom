// iPhone stand-ins for Apple TV-only SwiftUI calls, so the same screens build for iOS.
// On the TV these are the real focus-engine and Siri Remote commands; on the iPhone there is no remote
// to send them, so the stand-ins do nothing and touch drives the UI instead.
import SwiftUI

/// Sizes in these screens are designed for a TV; the iPhone uses 55% of them.
func tvScaled(_ value: CGFloat) -> CGFloat {
    #if os(iOS)
    return (value * 0.55).rounded()
    #else
    return value
    #endif
}

#if os(iOS)

enum MoveCommandDirection: Sendable {
    case up, down, left, right
}

extension View {
    func onMoveCommand(perform action: ((MoveCommandDirection) -> Void)?) -> some View { self }
    func onExitCommand(perform action: (() -> Void)?) -> some View { self }
    func onPlayPauseCommand(perform action: (() -> Void)?) -> some View { self }
    func focusSection() -> some View { self }
    func focusScope(_ namespace: Namespace.ID) -> some View { self }
    func prefersDefaultFocus(_ prefersDefaultFocus: Bool = true, in namespace: Namespace.ID) -> some View { self }
}
#endif
