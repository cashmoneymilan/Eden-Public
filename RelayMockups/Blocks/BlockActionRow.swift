import SwiftUI

/// Quiet, secondary actions inside a store-backed block. Cards live in the owning message, directly below it.
struct BlockActionRow: View {
    var actions: [BlockAction]
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        let visible = store.chat.visibleBlockActions(actions)
        if !visible.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons(visible) }
                VStack(alignment: .leading, spacing: 10) { buttons(visible) }
            }
            .padding(.top, 14)
        }
    }

    @ViewBuilder private func buttons(_ actions: [BlockAction]) -> some View {
        ForEach(actions) { action in
            let status = store.chat.proposal(for: action)?.status
            Button {
                store.chat.proposeBlockAction(action)
            } label: {
                HStack(spacing: 6) {
                    if status == .applied { Image(systemName: "checkmark") }
                    Text(action.label).fixedSize(horizontal: false, vertical: true)
                    if status == .applied { Text("Applied").foregroundStyle(look.mute) }
                }
            }
            .buttonStyle(RelayButton(kind: .secondary))
            .disabled(status == .pending || status == .applied)
            .accessibilityIdentifier("block-action-\(action.id)")
        }
    }
}
