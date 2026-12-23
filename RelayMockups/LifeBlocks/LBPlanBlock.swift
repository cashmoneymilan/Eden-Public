import SwiftUI

/// Today's plan. Items the data proves (food diary, sleep, steps, workouts, scale) tick themselves and carry a source
/// tag; the rest tick by tap through the action registry.
struct LBPlanBlock: View {
    var title = "Plan"
    /// You page: each row carries a coloured tag for the goal it serves; the source moves under the title.
    var goalTags = false
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var detail: LBPlanIndex?

    var body: some View {
        // Items set aside for today (onboarding's plan setup) sit under the list, not in the count.
        let tracked = store.lbTrackedPlan
        let items = tracked.map { store.lbPlanStatus($0) }
        let asideCount = store.care.commandments.filter { OBPrefs.untracked(on: store.todayKey).contains($0) }.count
        let done = items.filter(\.met).count
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, detail: items.isEmpty ? nil : goalTags ? "\(done) of \(items.count)" : "\(done) of \(items.count) · data ticks itself")
            Panel(padding: 14) {
                if items.isEmpty {
                    Text("No plan items yet.").font(TypeScale.secondary).foregroundStyle(look.mute).padding(.vertical, 6)
                }
                ForEach(items.indices, id: \.self) { k in
                    let s = items[k], i = tracked[k]
                    // The row opens what ticks it and the last 7 days; a tap-to-tick item ticks from its ring.
                    HStack(spacing: 12) {
                        if s.manualTick {
                            Button {
                                withAnimation(.snappy) { store.tickPlanItem(i, s) }
                            } label: {
                                LBTickRing(done: s.met, progress: s.progress, dataBacked: false)
                                    .padding(8).contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .padding(-8)
                            .accessibilityLabel(s.met ? "Untick \(s.title)" : "Tick \(s.title)")
                            .accessibilityAddTraits(s.met ? [.isSelected] : [])
                        } else {
                            LBTickRing(done: s.met, progress: s.progress, dataBacked: true)
                        }
                        Button { detail = LBPlanIndex(id: i) } label: { line(s) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows what ticks it and the last 7 days")
                    }
                    if k < items.count - 1 { Rule(inset: 34) }
                }
                if asideCount > 0 {
                    Rule().padding(.top, 4)
                    HStack {
                        Text(asideCount == 1 ? "1 item not tracked today" : "\(asideCount) items not tracked today")
                            .font(TypeScale.label).foregroundStyle(look.faint)
                        Spacer()
                        Button("Track all") {
                            let day = store.todayKey
                            for t in OBPrefs.untracked(on: day) { _ = store.chat.perform(.trackPlanToday(text: t, day: day, on: true)) }
                        }
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(look.accentInk).buttonStyle(.plain)
                    }
                    .padding(.top, 10).padding(.bottom, 2)
                }
            }
        }
        .plusGated(title, store: store)
        .sheet(item: $detail) { d in
            Group {
                if store.care.planItemIDs.indices.contains(d.id), let id = store.care.planItemIDs[d.id], store.care.goal(id) != nil {
                    GoalSheet(goalID: id)
                } else { LBSheet { LBPlanItemDetail(index: d.id) } }
            }.protoSheet(look, store: store).presentationDetents([.large])
        }
    }

    @ViewBuilder func line(_ s: LBPlanStatus) -> some View {
        if goalTags { taggedLine(s) } else { plainLine(s) }
    }

    func taggedLine(_ s: LBPlanStatus) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.system(size: 15)).foregroundStyle(s.met ? look.mute : look.ink)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let tag = s.tag { Text(tag).font(TypeScale.caption).foregroundStyle(look.mute).lineLimit(1) }
            }
            Spacer(minLength: 6)
            if let (name, color) = YouGoalTag.tag(s.backing, look) {
                HStack(spacing: 4) {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Text(name).font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(color == look.ink ? look.mute : color)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(color.opacity(0.14), in: .capsule)
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    func plainLine(_ s: LBPlanStatus) -> some View {
        HStack(spacing: 12) {
            Text(s.title).font(.system(size: 15)).foregroundStyle(s.met ? look.mute : look.ink)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if let tag = s.tag { LBSourceTag(symbol: s.symbol, text: tag) }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.faint)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

struct LBPlanIndex: Identifiable { var id: Int }

extension AppStore {
    /// Ticks a plan item. A supplement logs (or removes) today's dose via `.tickPlan`, with a toast and Undo.
    func tickPlanItem(_ i: Int, _ s: LBPlanStatus) {
        guard let applied = chat.perform(.tickPlan(index: i, on: !s.met)) else { return }
        if let id = s.supplementID, let sup = care.supplement(id) {
            capture.showToast(Toast(title: s.met ? "Removed today's \(sup.name.lowercased())" : "Took \(sup.name.lowercased())",
                                    detail: s.met ? nil : Clock.time(now), undo: applied.undo))
        }
    }
}
