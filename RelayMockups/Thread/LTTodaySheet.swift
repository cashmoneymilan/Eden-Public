import SwiftUI

/// The glance strip, expanded: Life A's Today dashboard as a large sheet (recovery and strain, nutrition, the
/// self-ticking plan, pinned charts, sleep, heart, weight). Missing data stays missing; carbs and fat with no
/// target show the amount alone.
struct LTTodaySheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openDrill) var openDrill

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if let last = store.whoopSilentSince {
                        // These cards would otherwise show the last numbers WHOOP sent as if they were today's.
                        Label("No WHOOP data since \(store.whoopSilenceLabel(last)). It may need charging or a sync, so recovery below is from then.",
                              systemImage: "battery.25")
                            .font(typeScale.label).foregroundStyle(look.amber)
                    }
                    if let d = store.lbBodyToday {
                        HStack(spacing: 12) {
                            drill(.init(page: .metric, metric: .recovery), "Recovery, every day") { LiveRecoveryCard(day: d) }
                            drill(.init(page: .metric, metric: .strain), "Strain, every day") { LiveStrainCard(day: d) }
                        }
                    } else {
                        Text("No recovery data for today yet.").font(typeScale.secondary).foregroundStyle(look.mute)
                    }
                    LTNutritionPanel { openDrill(.init(page: .food_day, day: store.todayKey)) }
                    LBPlanBlock()
                    if !store.chat.pinned.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Pinned", detail: "from your questions")
                            ForEach(store.chat.pinned, id: \.metric) { c in
                                ChartBlock(spec: c).contextMenu {
                                    Button("Unpin", systemImage: "pin.slash") { _ = store.chat.perform(.unpinChart(c)) }
                                }
                            }
                        }
                    }
                    if store.lbBodyToday != nil {
                        drill(.init(page: .sleep), "Sleep and recovery page") { SleepPanel() }
                        drill(.init(page: .metric, metric: .hrv), "Heart rate variability, every day") { HeartPanel() }
                    }
                    BodyLine()
                }
                .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    /// A card that opens its full page (the same pages chat answers open).
    func drill<C: View>(_ spec: PageLinkSpec, _ label: String, @ViewBuilder _ c: () -> C) -> some View {
        Button { openDrill(spec) } label: { c().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityHint("Opens \(label)")
    }

    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Today").font(typeScale.sheetTitle).foregroundStyle(look.ink)
                Text("\(store.clock.dayTitle) · \(store.clock.timeText)").font(typeScale.subtitle).foregroundStyle(look.mute)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.mute)
                    .frame(width: 42, height: 42).edenTapTarget(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Close Today")
        }
    }
}

/// Nutrition for real data: calories against the target when there is one, protein against its target, carbs and
/// fat as plain amounts when the server holds no target for them.
struct LTNutritionPanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    /// Opens today's food diary from the panel.
    var open: (() -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let day = store.todayKey
        let t = store.totalsSoFar(day)
        let g = store.todayTargets
        let meals = Set(store.foodSoFar(day).map(\.meal)).count
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "Nutrition", detail: meals == 0 ? "nothing logged yet" : "\(meals) of 4 meals")
                Button { store.ui.openCapture() } label: {
                    Text("Log food").font(.system(size: 15 * fontScale)).foregroundStyle(look.accentInk)
                }
                .buttonStyle(.plain).padding(.trailing, 4)
            }
            Button { open?() } label: { panel(t, g) }
                .buttonStyle(.plain)
                .disabled(open == nil)
                .accessibilityHint("Opens today's food diary")
        }
    }

    func panel(_ t: Macros, _ g: FoodModel.Targets) -> some View {
            Panel {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.n(t.kcal)).font(typeScale.serifBig).foregroundStyle(look.ink)
                    Text(g.kcal > 0 ? "of \(Fmt.n(g.kcal)) kcal" : "kcal").font(typeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    if g.kcal > 0 {
                        Text(t.kcal <= g.kcal ? "\(Fmt.n(g.kcal - t.kcal)) left" : "\(Fmt.n(t.kcal - g.kcal)) over")
                            .font(.system(size: 14 * fontScale, weight: .medium).monospacedDigit())
                            .foregroundStyle(t.kcal <= g.kcal ? Domain.calories(look) : look.amber)
                    }
                }
                if g.kcal > 0 {
                    Ticks(value: t.kcal, target: g.kcal, color: Domain.calories(look), count: 48, height: 22, arch: true).padding(.top, 10)
                }
                VStack(spacing: 16) {
                    macro(g.proteinFloor > 0 ? "Protein · floor \(Fmt.n(g.proteinFloor))" : "Protein", t.protein, g.protein, Domain.protein(look))
                    macro("Carbs", t.carbs, g.carbs, Domain.carbs(look))
                    macro("Fat", t.fat, g.fat, Domain.fat(look))
                }
                .padding(.top, 22)
            }
            .contentShape(Rectangle())
    }

    @ViewBuilder func macro(_ name: String, _ value: Double, _ target: Double, _ color: Color) -> some View {
        if target > 0 {
            MacroRow(name: name, value: value, target: target, color: color)
        } else {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(color).frame(width: 7, height: 7).offset(y: -1)
                Text(name).font(typeScale.secondary).foregroundStyle(look.ink)
                Spacer()
                Text("\(Fmt.n(value))").font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                + Text(" g").font(.system(size: 13 * fontScale)).foregroundStyle(look.mute)
            }
        }
    }
}
