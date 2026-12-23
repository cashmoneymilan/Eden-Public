import SwiftUI

/// Life B · Do: the brief, a capture row, the live timeline of the day, due cards, and the plan checklist.
struct DoB: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 22) {
            PageHeader(title: "Do", subtitle: store.clock.dayTitle + (store.isEvening(at: store.now) ? " · evening" : "")).askContext(store.todayAskContext).appear()
            BriefCard().appear(0.02)
            CaptureRow().appear(0.04).id("capture")
            DayTotalsStrip().appear(0.05)
            DueCardsSlot()
            DayTimeline().appear(0.06).id("timeline")
            PlanChecklist().id("plan")
        }
        .protoPush()
    }
}

/// Speak, Photo, Scan, Search. Replaces Life A's + circle.
struct CaptureRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            tile("Speak", "mic.fill") { store.capture.beginListening(source: .sheet) }
            tile("Photo", "camera") { store.ui.openCapture(.photo) }
            tile("Scan", "barcode.viewfinder") { store.ui.openCapture(.scan) }
            tile("Search", "magnifyingglass") { store.ui.openCapture(.search) }
        }
    }
    func tile(_ t: String, _ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: s).font(.system(size: 18, weight: .regular)).foregroundStyle(t == "Speak" ? look.accentInk : look.ink)
                Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(look.ink)
            }
            .frame(maxWidth: .infinity).frame(height: 64)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
        .accessibilityLabel(t)
    }
}

/// Protein, calories and steps so far, with targets inline.
struct DayTotalsStrip: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let t = store.totalsSoFar(store.todayKey)
        let g = store.todayTargets
        HStack(spacing: 14) {
            item("Protein floor", Fmt.n(t.protein), "\(Fmt.n(g.proteinFloor)) g", Domain.protein(look))
            item("Calories", Fmt.n(t.kcal), Fmt.n(g.kcal), Domain.calories(look))
            item("Steps", Fmt.n(store.body.today?.steps ?? 0), "8–10k", look.mute)
        }
        .padding(.horizontal, 4)
    }
    func item(_ k: String, _ v: String, _ target: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) { Circle().fill(c).frame(width: 6, height: 6); Text(k).font(TypeScale.caption).foregroundStyle(look.mute) }
            (Text(v).font(.system(size: 18, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
             + Text(" / " + target).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where the due cards go: the Monday food check-in (Food agent) and the evening check-in (Training/Care agent).
/// Empty until they're wired at merge.
struct DueCardsSlot: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(spacing: 14) {
            if store.weeklyCheckInDue { WeeklyCheckInCard() }
            if store.care.eveningCheckInDue { EveningCheckInCard() }
        }
    }
}
