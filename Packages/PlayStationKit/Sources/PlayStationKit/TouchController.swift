// TouchController.swift
// An on-screen game controller for iPhone and iPhone Duo, for playing without a paired controller.
// It only reports what is being touched; the stream screen that hosts it maps that to the console's
// input format. Sizes follow the screen so it works on the Duo's outer and inner displays.
#if os(iOS)
import SwiftUI

public enum TouchPadButton: String, CaseIterable, Sendable {
    case a, b, x, y
    case dpadUp, dpadDown, dpadLeft, dpadRight
    case leftShoulder, rightShoulder
    case leftTrigger, rightTrigger
    case leftStickClick, rightStickClick
    case menu, view, home
}

/// Everything currently held on the on-screen controller.
/// Stick axes run -1...1 with right and down positive (screen directions).
public struct TouchPadState: Equatable, Sendable {
    public var buttons: Set<TouchPadButton> = []
    public var leftStick: CGPoint = .zero
    public var rightStick: CGPoint = .zero

    public init() {}
}

public struct TouchControllerOverlay: View {
    private let onChange: (TouchPadState) -> Void
    private let onHomeTap: () -> Void
    @State private var state = TouchPadState()

    /// - Parameters:
    ///   - onChange: called with the full state whenever a stick or button changes.
    ///   - onHomeTap: called when the home (Xbox / PS) button is tapped.
    public init(onChange: @escaping (TouchPadState) -> Void, onHomeTap: @escaping () -> Void) {
        self.onChange = onChange
        self.onHomeTap = onHomeTap
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // One unit of size: comfortable on a phone held sideways, not huge on the Duo's inner display.
            let u = max(44, min(72, min(w, h) / 9))
            let edge = max(18, u * 0.45)
            // Tall screens (the Duo's inner display) stack the D-pad above the left stick; short
            // ones (a phone held sideways) put it beside the stick so nothing overlaps.
            let tall = h >= u * 9.5

            ZStack {
                // Left side: stick at the bottom corner, D-pad near it, bumper and trigger at the top edge.
                TouchStick(radius: u * 1.25) { set(\.leftStick, $0) }
                    .position(x: edge + u * 1.45, y: h - edge - u * 1.45)
                dpad(unit: u)
                    .position(
                        x: tall ? edge + u * 1.45 : edge + u * 4.45,
                        y: tall ? h - edge - u * 4.6 : h - edge - u * 1.5
                    )
                key(.leftStickClick, "L3", width: u * 0.85, height: u * 0.85, fontScale: 0.3)
                    .position(
                        x: tall ? edge + u * 3.35 : edge + u * 3.1,
                        y: tall ? h - edge - u * 2.75 : h - edge - u * 3.45
                    )
                key(.leftTrigger, "LT", width: u * 1.7, height: u * 0.95)
                    .position(x: edge + u * 0.95, y: edge + u * 1.2)
                key(.leftShoulder, "LB", width: u * 1.7, height: u * 0.95)
                    .position(x: edge + u * 0.95, y: edge + u * 2.35)

                // Right side: face buttons at the bottom corner, right stick beside them.
                faceButtons(unit: u)
                    .position(x: w - edge - u * 1.55, y: h - edge - u * 2.0)
                TouchStick(radius: u * 1.05) { set(\.rightStick, $0) }
                    .position(x: w - edge - u * 4.5, y: h - edge - u * 1.25)
                key(.rightStickClick, "R3", width: u * 0.85, height: u * 0.85, fontScale: 0.3)
                    .position(x: w - edge - u * 3.35, y: h - edge - u * 3.6)
                key(.rightTrigger, "RT", width: u * 1.7, height: u * 0.95)
                    .position(x: w - edge - u * 0.95, y: edge + u * 1.2)
                key(.rightShoulder, "RB", width: u * 1.7, height: u * 0.95)
                    .position(x: w - edge - u * 0.95, y: edge + u * 2.35)

                // Centre top: View, Home, Menu.
                HStack(spacing: u * 0.5) {
                    key(.view, systemImage: "rectangle.on.rectangle", width: u * 0.8, height: u * 0.8)
                    homeKey(size: u * 0.9)
                    key(.menu, systemImage: "line.3.horizontal", width: u * 0.8, height: u * 0.8)
                }
                .position(x: w / 2, y: edge + u * 0.45)
            }
        }
        .onDisappear {
            // Never leave a button or stick held when the controls go away.
            state = TouchPadState()
            onChange(state)
        }
    }

    // MARK: - Pieces

    private func dpad(unit u: CGFloat) -> some View {
        let s = u * 0.92
        return ZStack {
            key(.dpadUp, systemImage: "chevron.up", width: s, height: s).offset(y: -s)
            key(.dpadDown, systemImage: "chevron.down", width: s, height: s).offset(y: s)
            key(.dpadLeft, systemImage: "chevron.left", width: s, height: s).offset(x: -s)
            key(.dpadRight, systemImage: "chevron.right", width: s, height: s).offset(x: s)
        }
        .frame(width: s * 3, height: s * 3)
    }

    private func faceButtons(unit u: CGFloat) -> some View {
        let s = u * 1.05
        let d = u * 1.0
        return ZStack {
            key(.y, "Y", width: s, height: s, round: true).offset(y: -d)
            key(.a, "A", width: s, height: s, round: true).offset(y: d)
            key(.x, "X", width: s, height: s, round: true).offset(x: -d)
            key(.b, "B", width: s, height: s, round: true).offset(x: d)
        }
        .frame(width: d * 2 + s, height: d * 2 + s)
    }

    private func homeKey(size: CGFloat) -> some View {
        Button(action: onHomeTap) {
            Image(systemName: "circle.circle")
                .font(.system(size: size * 0.55, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.14), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Home")
    }

    private func key(
        _ button: TouchPadButton,
        _ title: String? = nil,
        systemImage: String? = nil,
        width: CGFloat,
        height: CGFloat,
        round: Bool = false,
        fontScale: CGFloat = 0.38
    ) -> some View {
        TouchKey(
            title: title,
            systemImage: systemImage,
            width: width,
            height: height,
            cornerRadius: round ? min(width, height) / 2 : min(width, height) * 0.32,
            fontSize: min(width, height) * fontScale
        ) { pressed in
            if pressed {
                state.buttons.insert(button)
            } else {
                state.buttons.remove(button)
            }
            onChange(state)
        }
        .accessibilityLabel(button.rawValue)
    }

    private func set(_ keyPath: WritableKeyPath<TouchPadState, CGPoint>, _ value: CGPoint) {
        state[keyPath: keyPath] = value
        onChange(state)
    }
}

/// A button that reports press and release (so it can be held), independent of other touches.
private struct TouchKey: View {
    let title: String?
    let systemImage: String?
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let fontSize: CGFloat
    let onPress: (Bool) -> Void
    @State private var pressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(Color.white.opacity(pressed ? 0.5 : 0.14))
            shape.stroke(Color.white.opacity(0.4), lineWidth: 1.5)
            if let title {
                Text(title)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: fontSize, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(width: width, height: height)
        .contentShape(shape)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    onPress(true)
                }
                .onEnded { _ in
                    pressed = false
                    onPress(false)
                }
        )
        .onDisappear {
            if pressed {
                pressed = false
                onPress(false)
            }
        }
    }
}

/// A thumbstick: drag anywhere on it; the knob follows and springs back on release.
private struct TouchStick: View {
    let radius: CGFloat
    let onChange: (CGPoint) -> Void
    @State private var knob: CGSize = .zero

    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.08))
            Circle().stroke(Color.white.opacity(0.35), lineWidth: 1.5)
            Circle()
                .fill(Color.white.opacity(0.45))
                .frame(width: radius * 0.9, height: radius * 0.9)
                .offset(knob)
        }
        .frame(width: radius * 2, height: radius * 2)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    var dx = value.location.x - radius
                    var dy = value.location.y - radius
                    let reach = radius * 0.8
                    let length = (dx * dx + dy * dy).squareRoot()
                    if length > reach, length > 0 {
                        dx *= reach / length
                        dy *= reach / length
                    }
                    knob = CGSize(width: dx, height: dy)
                    onChange(CGPoint(x: dx / reach, y: dy / reach))
                }
                .onEnded { _ in
                    knob = .zero
                    onChange(.zero)
                }
        )
    }
}
#endif
