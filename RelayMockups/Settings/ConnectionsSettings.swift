import AuthenticationServices
import SwiftUI
import UIKit

/// Settings → Connections → WHOOP. Each person signs in to their own WHOOP account on WHOOP's page
/// (server: whoop_oauth.py); the server keeps the sign-in and fetches new days. Disconnecting revokes it
/// and deletes the WHOOP days it stored.
struct ConnectionsSettings: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    let live: LiveStore
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var busy = false
    @State private var note: String?
    @State private var confirmDisconnect = false
    @State private var signIn = WhoopSignIn()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Connections")
            Panel(padding: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg").font(.system(size: 15)).foregroundStyle(look.mute).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WHOOP").font(typeScale.body).foregroundStyle(look.ink)
                        Text(status).font(typeScale.label).foregroundStyle(statusColor)
                    }
                    Spacer(minLength: 8)
                    if busy { BrailleSpinner(size: 13) } else { action }
                }
                .padding(.vertical, 11)
            }
            Text(note ?? caption)
                .font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task { await live.refreshWhoop() }
        .confirmationDialog("Disconnect WHOOP?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect and delete WHOOP days", role: .destructive, action: disconnect)
        } message: {
            Text("\(AppIdentity.name) stops reading WHOOP and deletes the WHOOP days it stored. Your WHOOP account keeps everything.")
        }
    }

    @ViewBuilder private var action: some View {
        let w = live.whoopConnection
        if w?.connected == true && w?.needsReconnect != true {
            Button("Disconnect") { confirmDisconnect = true }
                .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.mute)
        } else if w?.configured == true {
            Button(w?.needsReconnect == true ? "Reconnect" : "Connect", action: connect)
                .font(.system(size: 15 * fontScale, weight: .semibold)).foregroundStyle(look.accentInk)
        }
    }

    private var status: String {
        guard let w = live.whoopConnection else { return "Checking…" }
        if w.needsReconnect { return "Sign-in expired" }
        if w.connected {
            return w.lastSync.map { "Connected · updated \(store.clock.relativeDay($0)) \(Clock.time($0))" } ?? "Connected · first sync running"
        }
        if w.bridge { return "Through your WHOOP bridge" }
        return w.configured ? "Not connected" : "Not available yet"
    }

    private var statusColor: Color {
        live.whoopConnection?.needsReconnect == true ? look.red : look.mute
    }

    private var caption: String {
        "Recovery, sleep, strain and workouts come from WHOOP's official connection. You sign in on WHOOP's own page; \(AppIdentity.name) never sees your WHOOP password."
    }

    private func connect() {
        busy = true; note = nil
        Task {
            defer { busy = false }
            do {
                let url = try await live.whoopConnectURL()
                switch await signIn.run(url) {
                case "connected":
                    note = "Connected. The last 30 days are on their way; they usually arrive within a minute."
                    await live.refreshWhoop()
                    try? await Task.sleep(for: .seconds(20))
                    await store.refreshLive()
                    await live.refreshWhoop()
                case "denied": note = "WHOOP wasn't connected because access wasn't allowed."
                case nil: break                                     // closed the sheet
                default: note = "WHOOP didn't finish connecting. Try again in a moment."
                }
            } catch {
                note = error.localizedDescription
            }
        }
    }

    private func disconnect() {
        busy = true; note = nil
        Task {
            defer { busy = false }
            do {
                try await live.disconnectWhoop()
                note = "Disconnected. The WHOOP days \(AppIdentity.name) stored were deleted."
                await store.refreshLive()
            } catch { note = error.localizedDescription }
        }
    }
}

/// WHOOP's sign-in page in the system web sheet. The server ends at eden://whoop?status=…, which the sheet catches.
@MainActor
final class WhoopSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// "connected", "denied" or "failed"; nil if the person closed the sheet.
    func run(_ url: URL) async -> String? {
        await withCheckedContinuation { continuation in
            let s = ASWebAuthenticationSession(url: url, callback: .customScheme(EdenShared.urlScheme)) { callback, _ in
                let status = callback.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                    .queryItems?.first { $0.name == "status" }?.value
                continuation.resume(returning: callback == nil ? nil : (status ?? "failed"))
            }
            s.prefersEphemeralWebBrowserSession = false
            s.presentationContextProvider = self
            session = s
            if !s.start() { continuation.resume(returning: "failed") }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let windows = scenes.flatMap(\.windows)
            return windows.first(where: \.isKeyWindow) ?? windows.first ?? UIWindow(windowScene: scenes.first!)
        }
    }
}
