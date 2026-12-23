import StoreKit
import SwiftUI

struct PlusPaywall: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @ObservedObject var plus: PlusStore
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var manage = false
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    DetailHeader(title: "Eden Plus", subtitle: plus.isPlus ? plus.statusText : nil)
                    if !plus.isPlus {
                        Text("Ask Eden questions, log a plate photo, and see Daybreak, your plan and Roots. Talk through a fresh start with Eden.")
                            .font(typeScale.body).foregroundStyle(look.mute)
                        ForEach([PlusStore.yearly, PlusStore.monthly], id: \.self) { id in
                            if let product = plus.products.first(where: { $0.id == id }) {
                                plan(product)
                            }
                        }
                        if loading { ProgressView("Loading plans…") }
                        else if plus.products.count < PlusStore.productIDs.count {
                            Button("Reload plans") { Task { await load() } }
                                .buttonStyle(RelayButton(kind: .secondary, full: true))
                        }
                        Text("Subscriptions renew automatically until canceled in your App Store subscriptions.")
                            .font(typeScale.caption).foregroundStyle(look.mute)
                    }
                    if let message = plus.message {
                        Text(message).font(typeScale.secondary).foregroundStyle(look.ink)
                    }
                    if plus.busy { ProgressView() }
                    Button("Restore purchases") { Task { await plus.restore() } }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button("Manage subscriptions") { manage = true }
                        .buttonStyle(RelayButton(kind: .ghost, full: true))
                    HStack(spacing: 22) {
                        Link("Terms", destination: URL(string: "https://askeden.app/terms")!)
                        Link("Privacy", destination: URL(string: "https://askeden.app/privacy")!)
                    }.font(typeScale.label)
                }
                .disabled(plus.busy)
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .background(SheetBackground().ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(role: .close) { dismiss() }.tint(look.ink) }
            }
            .manageSubscriptionsSheet(isPresented: $manage)
        }
        .task { if !plus.isPlus { await load() } }
    }

    private func load() async {
        loading = true
        await plus.loadProducts()
        loading = false
    }

    private func plan(_ product: Product) -> some View {
        let yearly = product.id == PlusStore.yearly
        let trial = yearly && plus.offersYearlyTrial
        return Panel(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(yearly ? "Yearly" : "Monthly").font(typeScale.section)
                Text(product.displayPrice + (yearly ? " / year" : " / month")).font(typeScale.serifMid)
                if yearly {
                    let equivalent = (product.price / 12).formatted(product.priceFormatStyle)
                    Text("\(equivalent) per month, billed yearly").font(typeScale.label).foregroundStyle(look.mute)
                }
                if trial {
                    Text("1 week free, then \(product.displayPrice) per year.")
                        .font(typeScale.secondary).foregroundStyle(look.mute)
                }
                Button(trial ? "Start free trial" : "Subscribe " + (yearly ? "yearly" : "monthly")) {
                    Task { await plus.purchase(product) }
                }.buttonStyle(RelayButton(kind: yearly ? .primary : .secondary, full: true))
            }.foregroundStyle(look.ink)
        }
    }
}

struct PlusSettingsRow: View {
    @ObservedObject var plus: PlusStore
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            SettingRow(symbol: "sparkles", title: "Eden Plus", value: plus.statusText)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { PlusPaywall(plus: plus).protoSheet(look, store: store) }
    }
}

private struct PlusGate: ViewModifier {
    @ObservedObject var plus: PlusStore
    var title: String
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        if plus.isPlus { content }
        else {
            Button { store.requirePlus() } label: { Label(title, systemImage: "lock.fill") }
                .buttonStyle(RelayButton(kind: .secondary, full: true))
                .accessibilityHint("Opens Eden Plus")
        }
    }
}

extension View {
    @ViewBuilder func plusGated(_ title: String, store: AppStore) -> some View {
        if AppIdentity.isPublic { modifier(PlusGate(plus: store.plus, title: title)) }
        else { self }
    }
}

extension AppStore {
    /// Chat actions can also originate inside a presented sheet or full-screen voice session.
    @discardableResult func requirePlus() -> Bool {
        guard !plus.isPlus else { return true }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive })
                ?? scenes.first(where: { $0.activationState == .foregroundInactive }),
              var presenter = scene.keyWindow?.rootViewController else { return false }
        while let child = presenter.presentedViewController { presenter = child }
        let scheme: ColorScheme = presenter.traitCollection.userInterfaceStyle == .dark ? .dark : .light
        let paywall = PlusPaywall(plus: plus).protoSheet(settings.look(system: scheme), store: self)
        let host = UIHostingController(rootView: paywall)
        guard type(of: presenter) != type(of: host) else { return false }
        host.modalPresentationStyle = .pageSheet
        presenter.present(host, animated: true)
        return false
    }
}
