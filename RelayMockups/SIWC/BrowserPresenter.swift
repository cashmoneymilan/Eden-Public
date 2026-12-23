// Ported from life-rebuild/health-finance HealthPanel/SIWC for the Life prototype. Keep in sync by hand.
import Foundation

/// Shows the authorize page. The real OAuth redirect goes to the http loopback
/// listener, not to this presenter; the presenter only needs to (a) open the URL,
/// (b) report a user dismissal, and (c) be dismissed programmatically once the
/// loopback listener has the code.
@MainActor
public protocol BrowserPresenting: AnyObject {
    func present(url: URL, onUserDismiss: @escaping @MainActor () -> Void) throws(SIWCError)
    func dismiss()
}

#if canImport(UIKit) && canImport(AuthenticationServices)
import AuthenticationServices
import UIKit

/// ASWebAuthenticationSession-based presenter.
///
/// Why a dummy callback scheme: ASWebAuthenticationSession only completes on a
/// custom-scheme (or https universal-link) callback, but SIWC requires an
/// `http://127.0.0.1:<port>/auth/callback` redirect. We therefore start the session with
/// a scheme that is never redirected to (`config.dummyCallbackScheme`). The browser
/// follows the loopback redirect to our in-process `LoopbackServer`, which receives the
/// code; the client then calls `dismiss()`, which `cancel()`s the session. The
/// resulting `canceledLogin` completion is ignored because it was programmatic.
/// `prefersEphemeralWebBrowserSession = false` so an existing ChatGPT login in Safari
/// can be reused (iOS shows the "wants to use openai.com to sign in" prompt).
@MainActor
public final class WebAuthPresenter: NSObject, BrowserPresenting, ASWebAuthenticationPresentationContextProviding {
    private let dummyScheme: String
    private var session: ASWebAuthenticationSession?
    private var dismissedProgrammatically = false

    public init(dummyScheme: String) {
        self.dummyScheme = dummyScheme
    }

    public func present(url: URL, onUserDismiss: @escaping @MainActor () -> Void) throws(SIWCError) {
        dismissedProgrammatically = false
        let s = ASWebAuthenticationSession(url: url, callback: .customScheme(dummyScheme)) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.session = nil
                if !self.dismissedProgrammatically { onUserDismiss() }
            }
        }
        s.prefersEphemeralWebBrowserSession = false
        s.presentationContextProvider = self
        session = s
        guard s.start() else {
            session = nil
            throw .presentationFailed
        }
    }

    public func dismiss() {
        dismissedProgrammatically = true
        session?.cancel()
        session = nil
    }

    public nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let windows = scenes.flatMap(\.windows)
            if let key = windows.first(where: \.isKeyWindow) ?? windows.first { return key }
            return UIWindow(windowScene: scenes.first!)
        }
    }
}
#endif
