import SwiftUI
import AuthenticationServices

/// Life Thread / Life Canvas: the connection to the user's real Life records.
/// Signed out → what signing in does + Sign in with Apple. Signed in → account, sync state, Refresh, Sign out.
/// Used as the first screen when there is no session, and from Settings → Your Life data.
struct LifeAccountView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var confirmSignOut = false
    /// Welcome mode: shown full-screen before the first sign-in, so it carries its own title.
    var welcome = false

    var body: some View {
        if let live = store.live {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if welcome {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(AppIdentity.isPublic ? AppIdentity.name : Variant.current.appName)
                                .font(TypeScale.pageTitle).foregroundStyle(look.ink)
                            Text(AppIdentity.isPublic ? "Food, training, sleep and recovery in one place, with a partner that knows them."
                                                      : "Runs on your real Life records")
                                .font(TypeScale.subtitle).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 56).appear()
                    } else {
                        DetailHeader(title: "Your Life data", subtitle: subtitle(live)).appear()
                    }
                    if live.signedIn { signedIn(live) } else { signedOut(live) }
                    if let issue = live.issue {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "exclamationmark.circle").font(.system(size: 13))
                            Text(issue).font(TypeScale.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(look.amber)
                        .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .background(SheetBackground().ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Sign out of Life?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await live.signOut() } }
            } message: {
                Text(live.pendingCount > 0
                     ? "\(live.pendingCount) unsent save\(live.pendingCount == 1 ? "" : "s") stay on this iPhone and send after you sign in again."
                     : "Your records stay on the Life server. This iPhone forgets the sign-in.")
            }
        }
    }

    private func subtitle(_ live: LiveStore) -> String {
        if live.needsSignIn { return "Signed out · saves are kept on this iPhone" }
        return live.signedIn ? "Signed in · \(Variant.current.appName)" : "Not signed in"
    }

    // MARK: Signed out

    @ViewBuilder func signedOut(_ live: LiveStore) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "What signing in does")
            if AppIdentity.isPublic { publicPoints } else { Panel(padding: 16) {
                point("person.crop.circle.badge.checkmark", "You sign in with the same Apple ID as the Life app. Only that Apple ID can open your records.")
                Rule(inset: 34)
                point("tray.full", "This app reads your real food diary, workouts, plan and WHOOP data from your Life server.")
                Rule(inset: 34)
                point("arrow.uturn.backward", "Anything it saves goes into the same records as Life, and every save can be undone.")
                Rule(inset: 34)
                point("lock", "The sign-in stays in this iPhone's Keychain. Sign out here any time.")
            } }
        }
        LifeAppleSignIn(live: live)
    }

    private var publicPoints: some View {
        Panel(padding: 16) {
            point("person.crop.circle.badge.checkmark", "Sign in with Apple. You can hide your email, and \(AppIdentity.name) never sees your Apple password.")
            Rule(inset: 34)
            point("lock", "Your logs live in your own private account. Nobody else can open them.")
            Rule(inset: 34)
            point("heart", "Apple Health and WHOOP stay yours. \(AppIdentity.name) reads only what you allow, to show your day.")
            Rule(inset: 34)
            point("trash", "Download or delete everything at any time, in Settings.")
        }
    }

    func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(look.mute).frame(width: 22)
            Text(text).font(TypeScale.secondary).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }

    // MARK: Signed in

    @ViewBuilder func signedIn(_ live: LiveStore) -> some View {
        Panel(padding: 16) {
            Line(symbol: "checkmark.seal", symbolColor: look.good, title: "Life records",
                 detail: live.isOnline == false ? "Offline · showing what was last synced" : "Connected")
            Rule(inset: 34)
            Line(symbol: "arrow.triangle.2.circlepath", title: syncTitle(live), detail: syncDetail(live))
        }
        if let message = live.message {
            Text(message).font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
        VStack(spacing: 12) {
            Button {
                Task { await store.refreshLive() }
            } label: {
                HStack(spacing: 10) {
                    if live.busy { BrailleSpinner(color: look.onPrimary, size: 13) }
                    Text(live.busy ? "Refreshing…" : "Refresh now")
                }
            }
            .buttonStyle(RelayButton(kind: .primary, full: true))
            .disabled(live.busy)
            Button("Sign Out") { confirmSignOut = true }
                .buttonStyle(RelayButton(kind: .secondary, full: true))
                .disabled(live.busy)
        }
    }

    private func syncTitle(_ live: LiveStore) -> String {
        if live.blockedCount > 0 { return "\(live.blockedCount) save\(live.blockedCount == 1 ? "" : "s") not accepted" }
        if live.pendingCount > 0 { return "\(live.pendingCount) save\(live.pendingCount == 1 ? "" : "s") waiting to send" }
        return "Everything is saved"
    }

    private func syncDetail(_ live: LiveStore) -> String {
        if live.isDraining { return "Sending now" }
        if let day = store.liveSyncedAt { return "Last refreshed \(Clock.time(day))" }
        return "Not refreshed yet"
    }
}

/// Sign in with Apple plus the one-time server challenge it needs (ported from the production app's AppleSignInPanel).
struct LifeAppleSignIn: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    let live: LiveStore
    @State private var challenge: JSONValue = .null
    @State private var state = UUID().uuidString
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SignInWithAppleButton(.continue) { request in
                request.requestedScopes = [.email]
                request.nonce = challenge["nonce"].string
                request.state = state
            } onCompletion: { result in
                Task { await complete(result) }
            }
            .signInWithAppleButtonStyle(look.isGlass ? .black : .white)
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .disabled(loading || live.busy || challenge["challenge"].string.isEmpty)
            .opacity(loading || live.busy || challenge["challenge"].string.isEmpty ? 0.5 : 1)
            HStack(spacing: 8) {
                if loading || live.busy { BrailleSpinner(size: 12) }
                Text(loading ? "Getting sign-in ready…" : live.busy ? "Loading your records…"
                     : AppIdentity.isPublic ? "New here? Signing in creates your account."
                     : "Use the Apple ID you use for Life. First time on this app? Choose Share My Email.")
                    .font(TypeScale.caption).foregroundStyle(look.faint)
            }
            .padding(.horizontal, 4)
            if let error {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).font(TypeScale.secondary).foregroundStyle(look.amber)
                    Button("Try Again") { Task { await prepare() } }
                        .font(.system(size: 15)).foregroundStyle(look.accentInk)
                }
                .padding(.horizontal, 4)
            }
        }
        .task { await prepare() }
    }

    private func complete(_ result: Result<ASAuthorization, Error>) async {
        do {
            let auth = try result.get()
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  credential.state == state, let data = credential.identityToken,
                  let token = String(data: data, encoding: .utf8) else {
                throw EntryError.invalid("Apple sign-in could not be verified.")
            }
            await live.signInApple(token: token, challenge: challenge["challenge"].string)
            if live.signedIn { await store.refreshLive() } else { await prepare() }
        } catch {
            if (error as? ASAuthorizationError)?.code != .canceled { self.error = error.localizedDescription }
            await prepare()
        }
    }

    private func prepare() async {
        loading = true; defer { loading = false }
        challenge = .null; state = UUID().uuidString
        do { challenge = try await live.appleChallenge(); error = nil } catch { self.error = error.localizedDescription }
    }
}
