import SwiftUI

/// Agreement to the terms and the health-data disclosure, once per account on this iPhone, before anything is
/// read or sent (App Store 1.4.1 / 5.1.1 / 5.1.2: say what leaves the device and that this isn't medical care).
/// Bump `version` when the wording changes materially so everyone sees it again.
@Observable final class ConsentCenter {
    static let shared = ConsentCenter()
    static let version = 1
    private let key = "consent.v\(ConsentCenter.version)"
    private(set) var agreed: Set<String>

    private init() {
        agreed = Set(UserDefaults.standard.stringArray(forKey: "consent.v\(ConsentCenter.version)") ?? [])
    }

    func given(_ account: String) -> Bool { agreed.contains(account) }

    func agree(_ account: String) {
        agreed.insert(account)
        UserDefaults.standard.set(Array(agreed), forKey: key)
        UserDefaults.standard.set(Date(), forKey: key + ".at")
    }

    /// Whether the app may read Health, ask for notifications or start onboarding yet.
    static func allows(_ store: AppStore) -> Bool {
        guard let live = store.live, live.signedIn, !LiveDebug.offlineReview,
              !LaunchArgs.has("--no-permission-prompts") else { return true }
        return shared.given(live.account)
    }
}

struct ConsentView: View {
    let live: LiveStore
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.openURL) private var openURL
    @State private var confirmSignOut = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Before you start").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                    Text("What \(AppIdentity.name) is, and where your data goes.")
                        .font(TypeScale.subtitle).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 56).appear()

                Panel(padding: 16) {
                    point("stethoscope", "A partner, not a clinician",
                          "\(AppIdentity.name) tracks food, training, sleep and recovery and suggests what to do next. It doesn't diagnose or treat anything and isn't a substitute for your doctor. Check with a clinician before changing medication, injections, or a diet for a health condition.")
                    Rule(inset: 34)
                    point("lock", "Your records are yours",
                          "They're kept in your private account. Apple Health and WHOOP are read only, and only what you allow. Nothing is sold or used for ads.")
                    Rule(inset: 34)
                    point("arrow.up.forward.circle", "When something leaves your iPhone",
                          "\(AppIdentity.name)'s answers run on your iPhone unless you connect ChatGPT in Settings; then your question, any photo, and the records it needs go to OpenAI through your own ChatGPT account. Choosing a cloud voice sends what you say to Cartesia. Food searches send only the food name or barcode to food databases.")
                    Rule(inset: 34)
                    point("trash", "Leave whenever you like",
                          "Download or delete everything in Settings → Account.")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Button { ConsentCenter.shared.agree(live.account) } label: { Text("Agree and continue") }
                        .buttonStyle(RelayButton(kind: .accent, full: true))
                    Text("By continuing you agree to the Terms and the Privacy Policy, and confirm you're 18 or older.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                    HStack(spacing: 20) {
                        Button("Terms") { openURL(LiveStore.base.appendingPathComponent("terms")) }
                        Button("Privacy Policy") { openURL(LiveStore.base.appendingPathComponent("privacy")) }
                        Spacer()
                        Button("Sign out") { confirmSignOut = true }.foregroundStyle(look.mute)
                    }
                    .buttonStyle(.plain).font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                    .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await live.signOut() } }
        }
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(look.mute).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink)
                Text(text).font(TypeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }
}
