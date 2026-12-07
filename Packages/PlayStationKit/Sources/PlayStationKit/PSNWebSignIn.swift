// PSNWebSignIn.swift
// iPhone: Sony's sign-in page opens in a sheet inside Anyroom. Once you're signed in, the "npsso"
// sign-in code is read from Sony's own cookie (or its code page) and handed back, so there is
// nothing to copy. Apple TV has no web view; it keeps the scan-and-paste step.
#if os(iOS)
import SwiftUI
import WebKit

struct PSNWebSignInView: View {
    let onCode: (String) -> Void
    let onCancel: () -> Void
    @State private var checkToken = 0

    var body: some View {
        NavigationStack {
            PSNWebView(checkToken: checkToken, onCode: onCode)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .top) {
                    Text("Tap Sign In at the top of the page. Anyroom continues by itself once you're signed in.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
                .navigationTitle("PlayStation sign-in")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("I'm signed in") { checkToken += 1 }
                    }
                }
        }
    }
}

private struct PSNWebView: UIViewRepresentable {
    let checkToken: Int
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view
        context.coordinator.startWatching()
        view.load(URLRequest(url: PlayStationHub.accountPageURL))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.lastCheckToken != checkToken else { return }
        context.coordinator.lastCheckToken = checkToken
        // Sony's code page shows {"npsso": "..."} once signed in.
        view.load(URLRequest(url: PlayStationHub.npssoURL))
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCode: (String) -> Void
        weak var webView: WKWebView?
        var lastCheckToken = 0
        private var timer: Timer?
        private var finished = false
        private var triedFallback = false

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func startWatching() {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkCookies() }
            }
        }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        private func finish(_ code: String) {
            guard !finished, !code.isEmpty else { return }
            finished = true
            stop()
            onCode(code)
        }

        private func checkCookies() {
            guard let store = webView?.configuration.websiteDataStore.httpCookieStore else { return }
            store.getAllCookies { [weak self] cookies in
                guard let cookie = cookies.first(where: {
                    $0.name == "npsso" && $0.domain.hasSuffix("sony.com") && !$0.value.isEmpty
                }) else { return }
                MainActor.assumeIsolated { self?.finish(cookie.value) }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            checkCookies()
            guard webView.url?.path.hasSuffix("/ssocookie") == true else { return }
            webView.evaluateJavaScript("document.body.innerText") { [weak self] result, _ in
                guard let text = result as? String,
                      let data = text.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let code = json["npsso"] as? String else { return }
                MainActor.assumeIsolated { self?.finish(code) }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fallBack(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fallBack(webView)
        }

        /// If Sony's account page doesn't load, use playstation.com (Sign In is at the top).
        private func fallBack(_ webView: WKWebView) {
            guard !triedFallback else { return }
            triedFallback = true
            webView.load(URLRequest(url: PlayStationHub.signInURL))
        }
    }
}
#endif
