import SwiftUI
import UIKit

/// Settings → Account: who's signed in, the time zone days are counted in, a copy of your data,
/// and deleting the account (App Store guideline 5.1.1(v): deletion must be possible inside the app).
struct AccountSettings: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    let live: LiveStore
    /// The profile page shows only the data rows (name and time zone are above them there).
    var showsHeader = true
    @Environment(\.look) private var look
    @State private var exporting = false
    @State private var exported: ExportedFile?
    @State private var exportFailed: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsHeader { SectionHeader(title: "Account") }
            Panel(padding: 16) {
                if showsHeader {
                    Line(symbol: "person.crop.circle", title: "Signed in", detail: signedIn)
                    Rule(inset: 34)
                    Line(symbol: "clock", title: "Days count in", detail: zoneName)
                    Rule(inset: 34)
                }
                Button(action: export) {
                    Line(symbol: "square.and.arrow.down", title: "Download my data") {
                        if exporting { BrailleSpinner(size: 13) }
                    }
                }
                .buttonStyle(.plain)
                .disabled(exporting)
                Rule(inset: 34)
                NavigationLink { DeleteAccountView(live: live) } label: {
                    Line(symbol: "trash", symbolColor: look.red, title: "Delete account", chevron: true)
                }
                .buttonStyle(.plain)
            }
            Text(exportFailed ?? (showsHeader ? "Your time zone follows this iPhone. The download is a zip of everything \(AppIdentity.name) holds for you."
                                              : "The download is a zip of everything \(AppIdentity.name) holds for you. Deleting removes it all; Apple Health and WHOOP keep their own copies."))
                .font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
        .sheet(item: $exported) { file in ShareSheet(items: [file.url]).presentationDetents([.medium, .large]) }
    }

    private var signedIn: String {
        live.me?.email ?? live.me?.name ?? (live.account.isEmpty ? "—" : live.account)
    }

    private var zoneName: String {
        let zone = PersonZone.current
        let city = zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
        return city + " · " + (zone.abbreviation() ?? "")
    }

    private func export() {
        exporting = true; exportFailed = nil
        Task {
            defer { exporting = false }
            do { exported = ExportedFile(url: try await live.exportAccount()) }
            catch { exportFailed = error.localizedDescription }
        }
    }
}

struct ExportedFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Deleting is final, so it takes typing "delete" — a stray tap can't do it.
struct DeleteAccountView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    let live: LiveStore
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @State private var typed = ""
    @State private var deleting = false
    @State private var failure: String?

    private var armed: Bool { typed.trimmingCharacters(in: .whitespaces).lowercased() == "delete" && !deleting }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                DetailHeader(title: "Delete account", subtitle: "This can't be undone").appear()
                Panel(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(AppIdentity.name) deletes, from its server:").font(typeScale.body).foregroundStyle(look.ink)
                        ForEach(["Every meal, workout, weigh-in, dose and check-in", "Your targets, plan, recipes and pantry",
                                 "Eden conversations and photos you sent", "Your connections, like WHOOP"], id: \.self) { item in
                            Label(item, systemImage: "minus").font(typeScale.secondary).foregroundStyle(look.mute)
                        }
                        Text("Apple Health and WHOOP keep their own copies; \(AppIdentity.name) doesn't touch those. Download your data first if you want a copy.")
                            .font(typeScale.caption).foregroundStyle(look.faint).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Type delete to confirm").font(typeScale.label).foregroundStyle(look.mute)
                    TextField("delete", text: $typed)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(typeScale.body).padding(12)
                        .relaySurface(radius: 12)
                }
                Button(role: .destructive, action: delete) {
                    HStack {
                        if deleting { BrailleSpinner(size: 13) }
                        Text(deleting ? "Deleting…" : "Delete my account").font(.system(size: 17 * fontScale, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent).tint(look.red)
                .disabled(!armed)
                if let failure {
                    Text(failure).font(typeScale.caption).foregroundStyle(look.red)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(SheetBackground().ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func delete() {
        deleting = true; failure = nil
        Task {
            do {
                try await live.deleteAccount()
                store.ui.showSettings = false
            } catch {
                failure = "Nothing was deleted. " + error.localizedDescription
                deleting = false
            }
        }
    }
}
