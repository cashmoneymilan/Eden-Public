import SwiftUI

/// Coach's one-line voice inside a page (K3). Same look as `CoachNote`, with working actions.
/// Text should come from `store.coach` (e.g. `store.coach.proteinNote()`), never invented facts.
///
///     if let note = store.coach.proteinNote() {
///         InlineCoachNote(text: note, actions: [("Log a shake", { store.capture.submit("Core Power") })])
///     }
struct InlineCoachNote: View {
    var text: String
    var stamp: String? = nil
    var actions: [(String, () -> Void)] = []
    /// Compact = no panel, for notes between diary rows.
    var compact = false
    @Environment(\.look) var look

    var body: some View {
        let content = HStack(alignment: .top, spacing: compact ? 10 : 12) {
            OrbView(state: .idle, size: compact ? 18 : 26).padding(.top, 1)
            VStack(alignment: .leading, spacing: 10) {
                if let stamp { Text(stamp).font(TypeScale.caption).foregroundStyle(look.faint) }
                Text(text).font(.system(size: compact ? 14 : 15)).foregroundStyle(compact ? look.mute : look.ink).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !actions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(actions.indices, id: \.self) { i in
                            Button(action: actions[i].1) {
                                Text(actions[i].0).font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(i == 0 ? look.onPrimary : look.ink)
                                    .padding(.horizontal, 13).frame(height: 32)
                                    .background {
                                        if i == 0 { Capsule().fill(look.primaryFill) }
                                        else { Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)) }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        if compact {
            content.padding(.vertical, 6)
        } else {
            content.padding(16).relaySurface(radius: 18)
        }
    }
}
