// PhoneCanvas.swift
// Anyroom's screens are designed in TV points (a 1920-point-wide TV). On iPhone and iPhone Duo the
// same layout is laid out on a wider "virtual" canvas and scaled down to fit, so every size,
// padding and font shrinks together and nothing runs off the edge. On Apple TV it does nothing.
import SwiftUI

public struct PhoneCanvas: ViewModifier {
    /// Width (in TV points) the screen is treated as at full scale. Phones use 50–100% of that.
    public static let designWidth: CGFloat = 1500
    public static let minimumScale: CGFloat = 0.5

    public init() {}

    /// The scale used for a container of the given width.
    public static func scale(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return min(1, max(minimumScale, width / designWidth))
    }

    public func body(content: Content) -> some View {
        #if os(iOS)
        GeometryReader { geo in
            let s = Self.scale(forWidth: geo.size.width)
            content
                .ignoresSafeArea()
                .frame(width: geo.size.width / s, height: geo.size.height / s)
                .scaleEffect(s, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        #else
        content
        #endif
    }
}

public extension View {
    /// Lays this TV-sized view out to fit an iPhone or iPhone Duo screen (no change on Apple TV).
    func phoneCanvas() -> some View { modifier(PhoneCanvas()) }
}
