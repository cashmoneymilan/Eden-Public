import Combine
import Foundation
import StoreKit

nonisolated struct PlusStatus: Codable, Equatable {
    enum Source: String, Codable { case owner, grant, apple }

    let plus: Bool
    let source: Source?
    let productID: String?
    let expiresAt: TimeInterval?
    let willRenew: Bool?
    let environment: String?

    enum CodingKeys: String, CodingKey {
        case plus, source, environment
        case productID = "product_id", expiresAt = "expires_at", willRenew = "will_renew"
    }

    var expiration: Date? { expiresAt.map(Date.init(timeIntervalSince1970:)) }

    func active(at date: Date) -> Bool {
        plus && (expiration.map { $0 > date } ?? true)
    }
}

enum PlusError: LocalizedError {
    case account, verification, otherAccount

    var errorDescription: String? {
        switch self {
        case .account: "Sign in to Eden and refresh your account to use Eden Plus."
        case .verification: "The App Store couldn’t verify this purchase."
        case .otherAccount: "This purchase belongs to a different Eden account."
        }
    }
}

@MainActor final class PlusStore: ObservableObject {
    static let yearly = "com.milan.eden.plus.yearly"
    static let monthly = "com.milan.eden.plus.monthly"
    static let productIDs: Set<String> = [yearly, monthly]

    private let live: LiveStore?
    private let defaults: UserDefaults?
    private let publicBuild: Bool
    private var account: UUID?
    private var updates: Task<Void, Never>?
    private var expirationTimer: Task<Void, Never>?
    private var statusRevision = 0

    @Published private(set) var products: [Product] = []
    @Published private(set) var offersYearlyTrial = false
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private var server: PlusStatus?
    @Published private var localExpiration: Date?

    init(live: LiveStore?, defaults: UserDefaults?, publicBuild: Bool = AppIdentity.isPublic) {
        self.live = live
        self.defaults = defaults
        self.publicBuild = publicBuild
        if publicBuild { selectAccount() }
    }

    deinit {
        updates?.cancel()
        expirationTimer?.cancel()
    }

    static func allowsAccess(publicBuild: Bool, serverPlus: Bool, localEntitlement: Bool) -> Bool {
        !publicBuild || serverPlus || localEntitlement
    }

    var isPlus: Bool {
        let signedIn = account != nil && live?.plusPersonID == account
        return Self.allowsAccess(publicBuild: publicBuild, serverPlus: signedIn && server?.active(at: .now) == true,
                                 localEntitlement: signedIn && (localExpiration ?? .distantPast) > .now)
    }

    /// Widgets can outlive the app process and must stop showing Daybreak at this deadline.
    var accessUntil: Date? {
        guard isPlus else { return .distantPast }
        if !publicBuild || (server?.plus == true && server?.expiration == nil) { return nil }
        return [server?.expiration, localExpiration].compactMap { $0 }.max()
    }

    var statusText: String {
        guard isPlus else { return "Free" }
        if !publicBuild || server?.source == .owner { return "Owner" }
        if let date = accessUntil {
            return "Active until " + date.formatted(date: .abbreviated, time: .omitted)
        }
        return "Active"
    }

    private func selectAccount() {
        let id = live?.plusPersonID
        guard account != id else { return }
        account = id
        localExpiration = nil
        server = id.flatMap { defaults?.data(forKey: cacheKey($0)) }
            .flatMap { try? JSONDecoder().decode(PlusStatus.self, from: $0) }
        message = nil
        scheduleExpiration()
    }

    private func cacheKey(_ id: UUID) -> String { "eden.plus." + id.uuidString }

    private func scheduleExpiration() {
        expirationTimer?.cancel()
        let now = Date()
        guard let next = [server?.expiration, localExpiration].compactMap({ $0 }).filter({ $0 > now }).min() else { return }
        expirationTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSince(now)))
            guard !Task.isCancelled, let self else { return }
            objectWillChange.send()
            scheduleExpiration()
        }
    }

    func listen() {
        guard publicBuild, updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                try? await deliver(result)
            }
        }
    }

    /// A fresh sign-in, foreground or reconnect also retries deliveries that were left unfinished offline.
    func refresh() async {
        guard publicBuild else { return }
        selectAccount()
        guard let person = account else { return }
        await readEntitlements(for: person)
        for await result in Transaction.unfinished {
            guard !Task.isCancelled, person == live?.plusPersonID else { return }
            try? await deliver(result)
        }
        guard !Task.isCancelled else { return }
        try? await syncStatus(for: person)
    }

    private func readEntitlements(for person: UUID) async {
        var latest: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let tx) = result, Self.productIDs.contains(tx.productID),
                  tx.appAccountToken == person, tx.revocationDate == nil, !tx.isUpgraded,
                  var end = tx.expirationDate else { continue }
            if end <= .now, let status = await tx.subscriptionStatus, status.state == .inGracePeriod,
               case .verified(let renewal) = status.renewalInfo, let grace = renewal.gracePeriodExpirationDate {
                end = grace
            }
            guard end > .now else { continue }
            latest = max(latest ?? end, end)
        }
        guard account == person, live?.plusPersonID == person else { return }
        localExpiration = latest
        scheduleExpiration()
    }

    func syncStatus(for person: UUID, signedTransaction: String? = nil) async throws {
        guard let live, live.plusPersonID == person else { throw PlusError.account }
        selectAccount()
        let revision = statusRevision
        let status = try await live.plusStatus(for: person, signedTransaction: signedTransaction)
        guard live.plusPersonID == person, account == person else { throw PlusError.account }
        guard statusRevision == revision else {
            // Another request completed out of order. Re-read after an acknowledged write.
            if signedTransaction != nil { try await syncStatus(for: person) }
            return
        }
        statusRevision += 1
        server = status
        defaults?.set(try JSONEncoder().encode(status), forKey: cacheKey(person))
        scheduleExpiration()
    }

    private func deliver(_ result: VerificationResult<Transaction>, restoring: Bool = false) async throws {
        guard case .verified(let tx) = result else { throw PlusError.verification }
        guard Self.productIDs.contains(tx.productID) else { return }
        selectAccount()
        guard let person = account else { throw PlusError.account }
        // Only an explicit restore can claim a legacy purchase that predates account tokens.
        guard tx.appAccountToken == person || (restoring && tx.appAccountToken == nil) else { throw PlusError.otherAccount }
        await readEntitlements(for: person)
        try await syncStatus(for: person, signedTransaction: result.jwsRepresentation)
        await tx.finish()
    }

    func loadProducts() async {
        message = nil
        do {
            products = try await Product.products(for: Self.productIDs)
            if products.isEmpty { message = "Plans couldn’t be loaded. Try again." }
            if let sub = products.first(where: { $0.id == Self.yearly })?.subscription,
               let offer = sub.introductoryOffer, offer.paymentMode == .freeTrial, offer.periodCount == 1,
               offer.period == .weekly || (offer.period.unit == .day && offer.period.value == 7) {
                offersYearlyTrial = await sub.isEligibleForIntroOffer
            } else { offersYearlyTrial = false }
        } catch { message = error.localizedDescription }
    }

    func purchase(_ product: Product) async {
        guard publicBuild, !busy, Self.productIDs.contains(product.id) else { return }
        guard let person = live?.plusPersonID else { message = PlusError.account.localizedDescription; return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await product.purchase(options: [.appAccountToken(person)]) {
            case .success(let verified): try await deliver(verified)
            case .pending: message = "Your purchase is waiting for App Store approval."
            case .userCancelled: break
            @unknown default: message = "The App Store couldn’t complete this purchase."
            }
        } catch { message = error.localizedDescription }
    }

    func restore() async {
        guard publicBuild, !busy else { return }
        guard let person = live?.plusPersonID else { message = PlusError.account.localizedDescription; return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await StoreKit.AppStore.sync()
            selectAccount()
            guard account == person else { throw PlusError.account }
            await readEntitlements(for: person)
            var firstFailure: Error?
            for await result in Transaction.currentEntitlements {
                guard live?.plusPersonID == person else { throw PlusError.account }
                do { try await deliver(result, restoring: true) } catch { firstFailure = firstFailure ?? error }
            }
            try await syncStatus(for: person)
            if let firstFailure { throw firstFailure }
            message = isPlus ? "Eden Plus is active." : "No active Eden Plus purchase was found."
        } catch { message = error.localizedDescription }
    }
}
