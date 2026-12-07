// StreamControllerInputHost.swift
// Defines stream controller input host for the Features / Streaming surface.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(GameController)
import GameController
#endif

/// How the 16:9 stream is fitted to a screen of another shape (the Duo's inner display is squarer).
enum StreamDisplayMode: String, CaseIterable {
    case fit
    case fill
    case stretch

    static let storageKey = "anyroom.xbox.displayMode"

    var label: String {
        switch self {
        case .fit: return "Fit"
        case .fill: return "Fill"
        case .stretch: return "Stretch"
        }
    }

    var next: StreamDisplayMode {
        switch self {
        case .fit: return .fill
        case .fill: return .stretch
        case .stretch: return .fit
        }
    }
}

#if os(tvOS) && canImport(UIKit) && canImport(GameController)
/// Root modal host for stream screens.
/// Uses GCEventViewController as the presented root to intercept controller menu/back presses
/// before tvOS dismisses the fullScreenCover.
struct StreamControllerInputHost<Content: View>: UIViewControllerRepresentable {
    let content: Content
    let onOverlayToggle: (() -> Void)?

    init(onOverlayToggle: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.onOverlayToggle = onOverlayToggle
        self.content = content()
    }

    func makeUIViewController(context: Context) -> StreamControllerInputViewController<Content> {
        StreamControllerInputViewController(rootView: content, onOverlayToggle: onOverlayToggle)
    }

    func updateUIViewController(_ uiViewController: StreamControllerInputViewController<Content>, context: Context) {
        uiViewController.hostingController.rootView = content
        uiViewController.onOverlayToggle = onOverlayToggle
    }
}

final class StreamControllerInputViewController<Content: View>: GCEventViewController {
    let hostingController: UIHostingController<Content>
    var onOverlayToggle: (() -> Void)?

    init(rootView: Content, onOverlayToggle: (() -> Void)? = nil) {
        self.hostingController = UIHostingController(rootView: rootView)
        self.onOverlayToggle = onOverlayToggle
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.insetsLayoutMarginsFromSafeArea = false
        // Disable controller-driven tvOS UI commands while streaming (B/Menu/etc).
        // Game input still arrives via GCController APIs.
        controllerUserInteractionEnabled = false

        hostingController.view.backgroundColor = .clear
        hostingController.view.insetsLayoutMarginsFromSafeArea = false

        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hostingController.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        _ = becomeFirstResponder()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if shouldHandleOverlayPress(presses) { return }
        if shouldSwallowMenuPress(presses) { return }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if shouldHandleOverlayPress(presses) {
            onOverlayToggle?()
            return
        }
        if shouldSwallowMenuPress(presses) { return }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if shouldHandleOverlayPress(presses) { return }
        if shouldSwallowMenuPress(presses) { return }
        super.pressesCancelled(presses, with: event)
    }

    private func shouldSwallowMenuPress(_ presses: Set<UIPress>) -> Bool {
        presses.contains { $0.type == .menu }
    }

    private func shouldHandleOverlayPress(_ presses: Set<UIPress>) -> Bool {
        presses.contains { $0.type == .playPause }
    }
}
#else
import GameController
import PlayStationKit
import StratixCore
import StratixModels

/// iPhone: there's no Siri Remote, so the stream gets a small control strip (on-screen controller
/// on/off, screen fit, stream menu) and, when no controller is paired, an on-screen controller.
struct StreamControllerInputHost<Content: View>: View {
    let onOverlayToggle: (() -> Void)?
    let content: Content

    @Environment(InputController.self) private var inputController
    @Environment(StreamController.self) private var streamController
    @AppStorage(StreamDisplayMode.storageKey) private var displayModeRaw = StreamDisplayMode.fit.rawValue
    @State private var showTouchControls = GCController.controllers().isEmpty

    init(onOverlayToggle: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.onOverlayToggle = onOverlayToggle
        self.content = content()
    }

    private var displayMode: StreamDisplayMode {
        StreamDisplayMode(rawValue: displayModeRaw) ?? .fit
    }

    var body: some View {
        content
            .overlay {
                // Hidden while the stream menu is open so the menu can be tapped.
                if showTouchControls, !streamController.isStreamOverlayVisible {
                    TouchControllerOverlay(
                        onChange: sendTouchState,
                        onHomeTap: { inputController.sendTouchControllerHomeTap() }
                    )
                    .ignoresSafeArea()
                }
            }
            .overlay(alignment: .topTrailing) { controlStrip }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
                showTouchControls = false
            }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
                if GCController.controllers().isEmpty {
                    showTouchControls = true
                }
            }
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
    }

    private var controlStrip: some View {
        HStack(spacing: 4) {
            stripButton(
                systemImage: showTouchControls ? "gamecontroller.fill" : "gamecontroller",
                label: "On-screen controller"
            ) {
                showTouchControls.toggle()
            }
            Button {
                displayModeRaw = displayMode.next.rawValue
            } label: {
                Text(displayMode.label)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(minWidth: 52, minHeight: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Screen fit: \(displayMode.label)")
            if let onOverlayToggle {
                stripButton(systemImage: "ellipsis", label: "Stream menu", action: onOverlayToggle)
            }
        }
        .padding(.horizontal, 6)
        .background(.black.opacity(0.45), in: Capsule())
        .padding(10)
    }

    private func stripButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 38, height: 34)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Maps the on-screen controller to the Xbox input frame (triggers are full presses).
    private func sendTouchState(_ state: TouchPadState) {
        var buttons: GamepadButtons = []
        for button in state.buttons {
            switch button {
            case .a: buttons.insert(.a)
            case .b: buttons.insert(.b)
            case .x: buttons.insert(.x)
            case .y: buttons.insert(.y)
            case .dpadUp: buttons.insert(.dpadUp)
            case .dpadDown: buttons.insert(.dpadDown)
            case .dpadLeft: buttons.insert(.dpadLeft)
            case .dpadRight: buttons.insert(.dpadRight)
            case .leftShoulder: buttons.insert(.leftShoulder)
            case .rightShoulder: buttons.insert(.rightShoulder)
            case .leftStickClick: buttons.insert(.leftThumb)
            case .rightStickClick: buttons.insert(.rightThumb)
            case .menu: buttons.insert(.menu)
            case .view: buttons.insert(.view)
            case .leftTrigger, .rightTrigger, .home: break
            }
        }
        inputController.sendTouchControllerFrame(
            buttons: buttons,
            leftThumb: SIMD2(Float(state.leftStick.x), Float(state.leftStick.y)),
            rightThumb: SIMD2(Float(state.rightStick.x), Float(state.rightStick.y)),
            triggers: SIMD2(
                state.buttons.contains(.leftTrigger) ? 1 : 0,
                state.buttons.contains(.rightTrigger) ? 1 : 0
            )
        )
    }
}
#endif
