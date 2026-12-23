import Foundation

/// Approve on a proposal card: runs the card's `AppAction` through the registry.
@MainActor
struct ProposalApplier {
    typealias Applied = ActionRegistry.Applied
    typealias Failure = ActionRegistry.Failure
    let store: AppStore
    var setBacking: (String, PlanBacking?) -> Void = { _, _ in }
    var setPinned: (ChartSpec, Bool) -> Void = { _, _ in }

    func apply(_ p: Proposal, source: ActivityEntry.Source = .coach) throws -> Applied {
        try ActionRegistry(store: store, setBacking: setBacking, setPinned: setPinned).perform(p.reviewedPayload, source: source)
    }
}
