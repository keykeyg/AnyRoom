// Anyroom's PlayStation screens for Apple TV: the console section on the Consoles page,
// pairing (PSN sign-in + PIN), and the full-screen stream with its menu and stats.
import Combine
import CoreImage.CIFilterBuiltins
import GameController
import SwiftUI
import UIKit
import ChiakiBridge

// MARK: - Platform helpers

/// Sizes are in TV points everywhere; on iPhone, `phoneCanvas()` scales whole screens to fit.
func ps(_ size: CGFloat) -> CGFloat { size }

#if os(tvOS)
let psMenuHint = "Play/Pause on the Siri Remote, or OPTIONS + SHARE on the controller, opens this menu."
#else
let psMenuHint = "The ••• button, or OPTIONS + SHARE on the controller, opens this menu."
#endif

extension View {
    /// Standard controls are tiny once a TV-sized screen is scaled to a phone; size them up there.
    @ViewBuilder func psPhoneControl(prominent: Bool = false) -> some View {
        #if os(tvOS)
        self
        #else
        if prominent {
            self.font(.system(size: 32, weight: .bold, design: .rounded))
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        } else {
            self.font(.system(size: 28, weight: .semibold, design: .rounded))
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
        #endif
    }

    /// A text box that is visibly a text box on iPhone.
    @ViewBuilder func psPhoneField() -> some View {
        #if os(tvOS)
        self
        #else
        self.font(.system(size: 34, weight: .semibold, design: .rounded))
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.45), lineWidth: 2))
        #endif
    }

    @ViewBuilder func psCardStyle() -> some View {
        #if os(tvOS)
        self.buttonStyle(.card)
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}

// MARK: - Consoles section

/// The PlayStation part of the Consoles page: every PS4/PS5 found on the network or added by address.
public struct PlayStationConsolesSection: View {
    @ObservedObject private var hub = PlayStationHub.shared
    @State private var pairing: PSConsole?
    @State private var streaming: PSConsole?
    @State private var addingAddress = false
    @State private var address = ""
    @State private var showingSettings = false
    private let onApplyMode: (AnyroomStreamMode) -> Void

    /// `onApplyMode` lets the app set the matching Xbox quality preset when the stream mode changes.
    public init(onApplyMode: @escaping (AnyroomStreamMode) -> Void = { _ in }) {
        self.onApplyMode = onApplyMode
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("PlayStation")
                    .font(.system(size: ps(32), weight: .heavy, design: .rounded))
                if hub.isSearching { ProgressView() }
                Spacer()
                Button("Stream settings & lag test") { showingSettings = true }
                Button("Search again") { hub.startDiscovery() }
                Button("Add by IP address") { addingAddress = true }
            }

            if hub.consoles.isEmpty {
                Text("No PS5 or PS4 found yet. Turn on Settings > System > Remote Play on your console, keep it on the same network as this Apple TV, then search again.")
                    .font(.system(size: ps(22), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 28) {
                        ForEach(hub.consoles) { console in
                            PSConsoleCard(console: console,
                                          onPlay: { streaming = console },
                                          onWake: { hub.wake(console) },
                                          onPair: { pairing = console },
                                          onForget: { hub.forget(console) })
                        }
                    }
                    .padding(.vertical, 24)
                }
                .scrollClipDisabled()
            }
        }
        .onAppear { hub.startDiscovery() }
        .onDisappear { hub.stopDiscovery() }
        .sheet(isPresented: $showingSettings) {
            AnyroomStreamSettingsView(onApplyMode: onApplyMode) { showingSettings = false }
        }
        .sheet(item: $pairing) { console in
            PSPairingView(console: console) { pairing = nil }
                .phoneCanvas()
        }
        .fullScreenCover(item: $streaming) { console in
            if let screen = hub.streamView(for: console, onExit: { streaming = nil }) {
                screen.ignoresSafeArea()
            } else {
                Text("Pair this console first.").onAppear { streaming = nil }
            }
        }
        .alert("Add a console by IP address", isPresented: $addingAddress) {
            TextField("192.168.1.20", text: $address)
            Button("Add") { hub.addConsole(address: address); address = "" }
            Button("Cancel", role: .cancel) { address = "" }
        } message: {
            Text("Find it on the console under Settings > Network > View Connection Status.")
        }
    }
}

struct PSConsoleCard: View {
    let console: PSConsole
    let onPlay: () -> Void
    let onWake: () -> Void
    let onPair: () -> Void
    let onForget: () -> Void

    private var status: String {
        switch console.power {
        case .awake: return console.runningApp.map { "On · \($0)" } ?? "On"
        case .standby: return "Rest mode"
        case .unknown: return console.address.isEmpty ? "Not found" : console.address
        }
    }

    var body: some View {
        Button(action: primaryAction) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: console.isPS5 ? "logo.playstation" : "gamecontroller.fill")
                    .font(.system(size: ps(44)))
                Text(console.name)
                    .font(.system(size: ps(28), weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text("\(console.kindName) · \(status)")
                    .font(.system(size: ps(20), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(primaryTitle)
                    .font(.system(size: ps(22), weight: .semibold, design: .rounded))
                    .padding(.top, 6)
            }
            .frame(width: ps(420), height: ps(230), alignment: .leading)
            .padding(24)
        }
        .psCardStyle()
        .contextMenu {
            if console.isRegistered {
                Button("Wake") { onWake() }
                Button("Pair again") { onPair() }
                Button("Forget this console", role: .destructive) { onForget() }
            } else {
                Button("Pair") { onPair() }
            }
        }
    }

    private var primaryTitle: String {
        if !console.isRegistered { return "Pair to play" }
        return console.power == .standby ? "Wake and play" : "Play"
    }

    private func primaryAction() {
        if !console.isRegistered { onPair(); return }
        if console.power == .standby { onWake() }
        onPlay()
    }
}

// MARK: - Pairing

struct PSPairingView: View {
    let console: PSConsole
    let onDone: () -> Void
    @ObservedObject private var hub = PlayStationHub.shared
    @State private var npsso = ""
    @State private var pin = ""
    @State private var working = false
    @State private var message: String?
    @State private var paired = false
    @State private var showingWebSignIn = false

    private func signIn(_ code: String) {
        working = true; message = nil
        Task {
            let ok = await hub.signIn(npsso: code)
            working = false
            message = ok ? nil : "That code didn't work. Codes expire quickly: sign in again to get a fresh one."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Pair \(console.name)")
                .font(.system(size: ps(44), weight: .heavy, design: .rounded))

            if paired {
                Text("Paired. Pick the console on the Consoles page to play.")
                    .font(.system(size: ps(26), weight: .medium, design: .rounded))
                Button("Done", action: onDone)
                    .psPhoneControl(prominent: true)
            } else if !hub.isSignedIn {
                signInStep
            } else {
                pinStep
            }

            if let message {
                Text(message)
                    .font(.system(size: ps(22), weight: .medium, design: .rounded))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(ps(80))
        .frame(maxWidth: 1400, alignment: .leading)
        .disabled(working)
    }

    #if os(iOS)
    /// iPhone: Sony's sign-in opens inside Anyroom and the code is picked up automatically.
    private var signInStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Step 1 of 2: sign in to PlayStation Network")
                .font(.system(size: ps(28), weight: .bold, design: .rounded))
            Text("Sign in with your PlayStation account. The page opens right here, and Anyroom picks up the sign-in by itself.")
                .font(.system(size: ps(24), weight: .medium, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showingWebSignIn = true
            } label: {
                Label(working ? "Signing in…" : "Sign in with PlayStation", systemImage: "person.crop.circle.badge.checkmark")
                    .font(.system(size: ps(30), weight: .bold, design: .rounded))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
            }
            .buttonStyle(.borderedProminent)
            Text("Or paste a sign-in (npsso) code:")
                .font(.system(size: ps(20), weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                TextField("npsso code", text: $npsso)
                    .font(.system(size: ps(24)))
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Use code") { signIn(npsso) }
                    .font(.system(size: ps(24), weight: .semibold))
                    .disabled(npsso.isEmpty)
            }
        }
        .sheet(isPresented: $showingWebSignIn) {
            PSNWebSignInView(
                onCode: { code in
                    showingWebSignIn = false
                    npsso = code
                    signIn(code)
                },
                onCancel: { showingWebSignIn = false }
            )
        }
    }
    #else
    private var signInStep: some View {
        HStack(alignment: .top, spacing: 60) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Step 1 of 2: sign in to PlayStation Network")
                    .font(.system(size: ps(28), weight: .bold, design: .rounded))
                Text("Easiest: on your iPhone, open Anyroom > Xbox & PS5 > this PS5 > Sign in with PlayStation, then tap \"Copy sign-in code for Apple TV\" and paste it below with the Apple TV keyboard on your iPhone.\n\nOr: sign in at playstation.com in Chrome on your phone (Safari often won't hand the code over), then scan this code and copy the long value after \"npsso\".")
                    .font(.system(size: ps(22), weight: .medium, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                TextField("npsso code", text: $npsso)
                    .textContentType(.oneTimeCode)
                Button(working ? "Signing in…" : "Sign in") {
                    working = true; message = nil
                    Task {
                        let ok = await hub.signIn(npsso: npsso)
                        working = false
                        message = ok ? nil : "That code didn't work. Codes expire quickly: open the page again and copy a fresh one."
                    }
                }
            }
            QRCodeView(text: PlayStationHub.npssoURL.absoluteString)
                .frame(width: ps(320), height: ps(320))
        }
    }
    #endif

    private var pinStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Step 2 of 2: enter the console's PIN")
                .font(.system(size: ps(28), weight: .bold, design: .rounded))
            Text(console.isPS5
                 ? "On your PS5, open Settings > System > Remote Play > Pair Device. Enter the 8-digit number it shows."
                 : "On your PS4, open Settings > Remote Play Connection Settings > Add Device. Enter the 8-digit number it shows.")
                .font(.system(size: ps(22), weight: .medium, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            TextField("8-digit PIN", text: $pin)
                .keyboardType(.numberPad)
                .psPhoneField()
            HStack(spacing: 24) {
                Button(working ? "Pairing…" : "Pair") {
                    working = true; message = nil
                    Task {
                        do {
                            try await hub.register(console, pin: pin)
                            paired = true
                        } catch {
                            message = error.localizedDescription
                        }
                        working = false
                    }
                }
                .psPhoneControl(prominent: true)
                .disabled(pin.count < 8)
                Button("Use a different PSN account") { hub.signOut() }
                    .psPhoneControl()
            }
            if !hub.psnOnlineId.isEmpty {
                Text("Signed in as \(hub.psnOnlineId)")
                    .font(.system(size: ps(20), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            #if os(iOS)
            if !npsso.isEmpty {
                Button {
                    UIPasteboard.general.string = npsso
                    message = "Copied. On the Apple TV's pairing screen, paste it with the Apple TV keyboard on your iPhone."
                } label: {
                    Label("Copy sign-in code for Apple TV", systemImage: "appletv")
                }
                .psPhoneControl()
            }
            #endif
        }
    }
}

struct QRCodeView: View {
    let text: String
    var body: some View {
        if let image = Self.make(text) {
            Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
        } else {
            Text(text).font(.footnote)
        }
    }

    static func make(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Stream

struct PSStreamScreen: View {
    let console: PSConsole
    let onExit: @MainActor () -> Void
    @StateObject private var session: StreamSession
    @State private var showMenu = false
    @AppStorage("anyroom.ps.stats") private var showStats = false
    @AppStorage("anyroom.ps.display") private var displayModeRaw = DisplayMode.fit.rawValue
    @State private var statsText = ""
    @State private var lastDropped: UInt64?
    @State private var pin = ""
    @State private var exited = false
    @State private var copiedLog = false
    /// Set when the console's refusal is recognised while still connecting, so the screen can say so
    /// right away instead of waiting out the engine's remaining attempts.
    @State private var refusal: PSFailureDiagnosis?

    init(console: PSConsole, connectInfo: StreamConnectInfo, onExit: @escaping @MainActor () -> Void) {
        self.console = console
        self.onExit = onExit
        _session = StateObject(wrappedValue: StreamSession(connectInfo: connectInfo, input: StreamInput()))
    }

    var body: some View {
        PSControllerInputHost(interactive: showMenu || needsRemote,
                              onMenuButton: { showMenu.toggle() }) {
            ZStack {
                Color.black.ignoresSafeArea()
                StreamVideoView(aspectRatio: 16.0 / 9.0, displayMode: DisplayMode(rawValue: displayModeRaw) ?? .fit) { view in
                    session.attachToView(view)
                }
                .ignoresSafeArea()

                stateOverlay
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .phoneCanvas()

                if showStats, case .connected = session.state, !statsText.isEmpty {
                    VStack {
                        HStack {
                            Text(statsText)
                                .font(.system(size: ps(20), weight: .semibold, design: .monospaced))
                                .padding(14)
                                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(40)
                    .phoneCanvas()
                }

                if showMenu {
                    menu
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .phoneCanvas()
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            chiaki_session_bridge_clear_recent_log()
            session.resume()
        }
        .onDisappear { session.shutdown() }
        .onReceive(session.$menuRequestToken.dropFirst()) { _ in showMenu = true }
        .onReceive(session.$state) { state in handle(state) }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            updateStats()
            stopEarlyIfConsoleRefused()
        }
    }

    /// The Siri Remote drives UIKit only while something on screen needs it.
    private var needsRemote: Bool {
        switch session.state {
        case .connected: return false
        default: return true
        }
    }

    @ViewBuilder
    private var stateOverlay: some View {
        if let refusal {
            failure(refusal.title, detail: refusal.summary, steps: refusal.steps)
        } else {
            sessionStateOverlay
        }
    }

    @ViewBuilder
    private var sessionStateOverlay: some View {
        switch session.state {
        case .idle, .connecting:
            VStack(spacing: 18) {
                ProgressView()
                Text("Connecting to \(console.name)…")
                    .font(.system(size: ps(30), weight: .bold, design: .rounded))
                if !session.connectionPhase.isEmpty {
                    Text(session.connectionPhase).foregroundStyle(.secondary)
                }
                Button("Cancel") { exit() }
            }
        case .connected:
            EmptyView()
        case .loginPinRequest(let incorrect):
            VStack(spacing: 18) {
                Text(incorrect ? "Wrong PIN. Try again." : "This console asks for its login passcode.")
                    .font(.system(size: ps(28), weight: .bold, design: .rounded))
                TextField("Passcode", text: $pin).keyboardType(.numberPad).frame(width: 400)
                HStack {
                    Button("Send") { session.sendLoginPin(pin); pin = "" }
                    Button("Cancel") { exit() }
                }
            }
            .padding(40)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
        case .createError(let code, let message):
            failure("Couldn't start the stream", detail: message ?? String(cString: chiaki_session_bridge_error_string(code)))
        case .quit(let reason, let reasonString):
            if chiaki_session_bridge_quit_reason_is_error(reason) {
                if let known = PSFailureDiagnosis.consoleRefusedLogin(
                    in: chiaki_session_bridge_recent_log(), consoleName: console.name, requireRefusedPort: false
                ) {
                    failure(known.title, detail: known.summary, steps: known.steps)
                } else {
                    failure("The stream ended", detail: reasonString ?? String(cString: chiaki_session_bridge_quit_reason_string(reason)))
                }
            } else {
                EmptyView()
            }
        }
    }

    /// While connecting: once the console has clearly refused (no login, no session id, video port
    /// closed), stop and explain. Otherwise the engine keeps trying for another ten seconds or so
    /// and ends on an error that has nothing to do with the cause.
    private func stopEarlyIfConsoleRefused() {
        guard refusal == nil, session.state == .connecting else { return }
        guard let known = PSFailureDiagnosis.consoleRefusedLogin(
            in: chiaki_session_bridge_recent_log(), consoleName: console.name, requireRefusedPort: true
        ) else { return }
        refusal = known
        session.shutdown()
    }

    /// The engine's trail around the FIRST problem: a few steps before it and what followed.
    /// (The last errors are usually just fallout from the first one.)
    private var failureLogLines: [String] {
        let all = chiaki_session_bridge_recent_log()
        guard let firstProblem = all.firstIndex(where: { $0.hasPrefix("E ") || $0.hasPrefix("W ") }) else {
            return Array(all.suffix(12))
        }
        let start = max(0, firstProblem - 6)
        return Array(all[start...].prefix(20))
    }

    private func failure(_ title: String, detail: String, steps: [String] = []) -> some View {
        VStack(spacing: 18) {
            Text(title).font(.system(size: ps(36), weight: .bold, design: .rounded)).multilineTextAlignment(.center)
            Text(detail).font(.system(size: ps(28), weight: .semibold, design: .rounded)).multilineTextAlignment(.center)
            if steps.isEmpty {
                Text("If the console is in rest mode, wake it first. If it was paired from another app or reset, pair it again.")
                    .font(.system(size: ps(22), weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text("\(index + 1)")
                                .font(.system(size: ps(26), weight: .heavy, design: .rounded))
                            Text(step)
                                .font(.system(size: ps(26), weight: .medium, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A recognised failure needs no log on screen; "Copy full details" still has all of it.
            let lines = steps.isEmpty ? failureLogLines : []
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What happened (send a screenshot or photo of this):")
                        .font(.system(size: ps(22), weight: .semibold, design: .rounded))
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: ps(20), weight: .regular, design: .rounded))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            }
            #if os(iOS)
            Button {
                UIPasteboard.general.string = chiaki_session_bridge_recent_log().joined(separator: "\n")
                copiedLog = true
            } label: {
                Label(copiedLog ? "Copied. Paste it in the chat." : "Copy full details", systemImage: "doc.on.doc")
            }
            .psPhoneControl()
            #endif
            Button("Back") { exit() }
                .psPhoneControl(prominent: true)
        }
        .frame(maxWidth: 1500)
        .padding(40)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
    }

    private var menu: some View {
        VStack(spacing: 22) {
            Text(console.name).font(.system(size: ps(34), weight: .heavy, design: .rounded))
            Button("Resume") { showMenu = false }
            Button(showStats ? "Hide stream stats" : "Show stream stats") { showStats.toggle(); showMenu = false }
            Button("Quit stream", role: .destructive) { exit() }
            Text(psMenuHint)
                .font(.system(size: ps(18), weight: .medium, design: .rounded)).foregroundStyle(.secondary)
        }
        .padding(48)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
    }

    private func handle(_ state: StreamState) {
        // Stopping early for a refusal must leave the explanation on screen.
        guard refusal == nil else { return }
        if case .quit(let reason, _) = state, !chiaki_session_bridge_quit_reason_is_error(reason) {
            exit()
        }
    }

    private func updateStats() {
        guard showStats, let m = session.metrics() else { return }
        let dropped = lastDropped.map { m.droppedFrames >= $0 ? m.droppedFrames - $0 : 0 } ?? 0
        lastDropped = m.droppedFrames
        statsText = String(format: "%ldx%ld  %.0f fps  %.1f Mbps  %.0f ms  loss %.1f%%  dropped %llu/s",
                           m.width, m.height, m.fps, m.bitrateMbps, m.rttMs, m.packetLoss * 100, dropped)
    }

    private func exit() {
        guard !exited else { return }
        exited = true
        session.shutdown()
        onExit()
    }
}

// MARK: - Controller routing

#if os(tvOS)

/// Hosts the stream so game-controller buttons go only to the console (Circle/B doesn't close the screen).
/// Play/Pause on the Siri Remote toggles Anyroom's menu; `interactive` hands the remote back to UIKit
/// while a menu or prompt is on screen.
struct PSControllerInputHost<Content: View>: UIViewControllerRepresentable {
    let interactive: Bool
    let onMenuButton: () -> Void
    let content: Content

    init(interactive: Bool, onMenuButton: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.interactive = interactive
        self.onMenuButton = onMenuButton
        self.content = content()
    }

    func makeUIViewController(context: Context) -> PSControllerInputViewController<Content> {
        PSControllerInputViewController(rootView: content, onMenuButton: onMenuButton)
    }

    func updateUIViewController(_ controller: PSControllerInputViewController<Content>, context: Context) {
        controller.hostingController.rootView = content
        controller.onMenuButton = onMenuButton
        controller.controllerUserInteractionEnabled = interactive
    }
}

final class PSControllerInputViewController<Content: View>: GCEventViewController {
    let hostingController: UIHostingController<Content>
    var onMenuButton: () -> Void

    init(rootView: Content, onMenuButton: @escaping () -> Void) {
        hostingController = UIHostingController(rootView: rootView)
        self.onMenuButton = onMenuButton
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        controllerUserInteractionEnabled = false
        hostingController.view.backgroundColor = .clear
        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hostingController.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        _ = becomeFirstResponder()
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .playPause }) { onMenuButton(); return }
        // Menu/Back closes Anyroom's menu while it's open; during play it never leaves the stream.
        if presses.contains(where: { $0.type == .menu }) {
            if controllerUserInteractionEnabled { onMenuButton() }
            return
        }
        super.pressesEnded(presses, with: event)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .playPause || $0.type == .menu }) { return }
        super.pressesBegan(presses, with: event)
    }
}

#else

/// iPhone: the stream fills the screen; a small button (or OPTIONS + SHARE on the controller) opens the menu.
struct PSControllerInputHost<Content: View>: View {
    let interactive: Bool
    let onMenuButton: () -> Void
    let content: Content

    init(interactive: Bool, onMenuButton: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.interactive = interactive
        self.onMenuButton = onMenuButton
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content
            Button(action: onMenuButton) {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(16)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}
#endif
