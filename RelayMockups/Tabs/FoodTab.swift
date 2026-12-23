import SwiftUI

/// Life A · Food: the diary. Day strip, macro ticks against targets, meals with Coach's notes between them,
/// the Monday check-in card and the "Hold to say what you ate" bar.
struct FoodTab: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Inside Food (FoodHub): the Diary | Groceries switch under the title, and the kitchen card that opens Groceries.
    var tabs: AnyView? = nil
    var openGroceries: (() -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var dayOffset = 0
    @State private var detail: FoodItemRef?
    @State private var searchMeal: Meal?
    @State private var showCheckIn = false

    var day: DayKey { store.clock.key(dayOffset) }
    var isToday: Bool { dayOffset == 0 }

    var body: some View {
        let t = store.food.totals(on: day)
        let targets = store.targets(for: day)
        Page(spacing: 22) {
            PageHeader(title: "Food", subtitle: subtitle, source: .food(nil)).askContext(store.foodAskContext).appear()
            if let tabs { tabs.padding(.top, -8) }

            FoodDayStrip(offset: $dayOffset).appear(0.02)

            if isToday && store.weeklyCheckInDue {
                WeeklyCheckInCard().appear(0.03)
            }

            MacroPanel(totals: t, targets: targets, isToday: isToday).appear(0.04)

            VStack(alignment: .leading, spacing: 18) {
                ForEach(Meal.diaryOrder) { meal in
                    mealSection(meal)
                }
                if !isToday, let s = store.coach.daySummary(day, food: store.food) {
                    InlineCoachNote(text: s, compact: true).padding(.horizontal, 4)
                }
            }
            .appear(0.06)

            if isToday, let openGroceries { KitchenLinkCard(open: openGroceries) }

            if isToday {
                Button { showCheckIn = true } label: {
                    Line(symbol: "calendar", title: "Weekly check-in",
                         detail: store.food.checkInRecords.last.map { "Last: week of \($0.weekTitle)" } ?? "Mondays · see this week so far", chevron: true)
                }
                .buttonStyle(.plain).padding(.horizontal, 4)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Life A hides the native tab bar and draws its own above the content, so clear it (and the workout capsule).
            if isToday {
                SayItBar().padding(.horizontal, 16)
                    .padding(.bottom, 10)
            } else if Variant.current.layoutA {
                Color.clear.frame(height: store.training.active == nil ? 84 : 140)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86), value: dayOffset)
        .sheet(item: $detail) { ref in
            FoodItemDetail(ref: ref).protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(item: $searchMeal) { meal in
            NavigationStack { SearchCapture(meal: meal, onClose: { searchMeal = nil }).toolbar(.hidden, for: .navigationBar) }
                .protoSheet(look, store: store).presentationDetents([.large])
        }
        .sheet(isPresented: $showCheckIn) {
            WeeklyCheckInView(closable: true).protoSheet(look, store: store).presentationDetents([.large])
        }
        .task { await demo() }
    }

    var subtitle: String {
        let d = store.clock.day(dayOffset)
        return isToday ? store.clock.dayTitle : Clock.format(d, "EEEE, MMMM d")
    }

    // MARK: Meals

    @ViewBuilder
    func mealSection(_ meal: Meal) -> some View {
        let entries = store.food.entries(on: day, meal: meal)
        let m = entries.reduce(Macros()) { $0 + $1.macros }
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(meal.heading).font(typeScale.section).foregroundStyle(look.ink)
                if !entries.isEmpty {
                    Text("\(grouped(m.kcal)) kcal").font(typeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                    Text("\(grouped(m.protein)) g P").font(typeScale.label.monospacedDigit()).foregroundStyle(Domain.protein(look))
                }
                Spacer()
                if isToday {
                    Button { searchMeal = meal } label: {
                        Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accentInk)
                            .frame(width: 34, height: 30).edenTapTarget(width: 34, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add to \(meal.title.lowercased())")
                }
            }
            .padding(.horizontal, 4)

            if entries.isEmpty {
                if isToday {
                    Button { searchMeal = meal } label: {
                        Text(meal == .snack ? "Nothing yet" : "Not logged yet").font(typeScale.secondary).foregroundStyle(look.faint)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.horizontal, 4)
                } else {
                    Text("Nothing logged").font(typeScale.secondary).foregroundStyle(look.faint).padding(.horizontal, 4).padding(.vertical, 8)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { e in
                        if let title = e.title, e.items.count > 1 {
                            HStack(spacing: 5) {
                                if store.food.isTrusted(e.key) { Image(systemName: "checkmark.shield").font(.system(size: 10, weight: .medium)) }
                                Text(title).font(typeScale.caption)
                            }
                            .foregroundStyle(look.faint).padding(.top, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(e.items) { item in
                            Button { detail = FoodItemRef(entryID: e.id, itemID: item.id) } label: { row(item, entry: e) }
                                .buttonStyle(.plain)
                            Rule()
                        }
                    }
                }
                .padding(.horizontal, 4)
            }

            if let note = noteAfter(meal) {
                InlineCoachNote(text: note.text, actions: note.suggestShake ? [("Log a Core Power", logShake)] : [], compact: true)
                    .padding(.horizontal, 4).padding(.top, 4)
                    .transition(.opacity)
            }
        }
    }

    func row(_ item: FoodItem, entry: FoodEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(typeScale.body).foregroundStyle(look.ink).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(item.amount) · \(Clock.time(entry.time))").font(typeScale.label).foregroundStyle(look.mute)
                    if item.source == .estimate || item.source == .photo {
                        Text(item.source == .photo ? "Photo estimate" : "Estimate").font(typeScale.caption).foregroundStyle(look.amber)
                    }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(grouped(item.kcal)).font(.system(size: 15 * fontScale).monospacedDigit()).foregroundStyle(look.ink)
                Text("\(grouped(item.protein)) g P").font(typeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// A note under each logged meal today; the latest one looks ahead. Past days get a summary at the bottom instead.
    func noteAfter(_ meal: Meal) -> ScriptedCoachEngine.FoodNote? {
        guard isToday else { return nil }
        let es = store.food.entries(on: day)
        guard let latest = es.max(by: { $0.time < $1.time }), es.contains(where: { $0.meal == meal }) else { return nil }
        // Only the latest meal and dinner-free mid-day meals get a note, to keep the diary quiet.
        let isLatest = latest.meal == meal
        if !isLatest && meal != .breakfast && meal != .lunch { return nil }
        return store.coach.foodNote(after: meal, day: day, isLatestToday: isLatest, food: store.food)
    }

    func logShake() {
        guard let def = FoodLibrary.food("corepower") else { return }
        store.logFoods([FoodItem(def, qty: 1)], meal: Meal.at(store.clock.now))
    }

    // MARK: Demo launch args (screenshots)

    /// `--food-day -2`, `--food-open detail|checkin|search`
    func demo() async {
        if let d = LaunchArgs.value("--food-day"), let o = Int(d) { dayOffset = max(-7, min(0, o)) }
        try? await Task.sleep(for: .milliseconds(900))
        switch LaunchArgs.value("--food-open") {
        case "detail":
            if let e = store.food.entries(on: day).first, let i = e.items.first { detail = FoodItemRef(entryID: e.id, itemID: i.id) }
        case "checkin": showCheckIn = true
        case "search": searchMeal = Meal.at(store.clock.now)
        case "scan": store.ui.openCapture(.scan)
        case "photo": store.ui.openCapture(.photo)
        default: break
        }
    }
}

struct FoodItemRef: Identifiable, Hashable {
    var entryID: UUID
    var itemID: UUID
    var id: String { "\(entryID)-\(itemID)" }
}

// MARK: Day strip

/// Today and the past week. Tap a day to see its diary.
struct FoodDayStrip: View {
    @EdenTypography private var fontScale
    @Binding var offset: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 4) {
            ForEach(-7...0, id: \.self) { o in
                let d = store.clock.day(o)
                let sel = o == offset
                let key = store.clock.key(o)
                let logged = !store.food.entries(on: key).isEmpty
                Button { offset = o } label: {
                    VStack(spacing: 3) {
                        Text(o == 0 ? "Today" : Clock.format(d, "EEE")).font(.system(size: 11 * fontScale, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(sel ? look.onPrimary.opacity(0.8) : look.mute)
                        Text(Clock.format(d, "d")).font(.system(size: 16 * fontScale, weight: .medium).monospacedDigit())
                            .foregroundStyle(sel ? look.onPrimary : look.ink)
                        Circle().fill(store.food.isComplete(key) ? (sel ? look.onPrimary : look.accentInk) : (logged ? look.faint : .clear))
                            .frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity).frame(height: 58)
                    .background { if sel { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(look.primaryFill) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Clock.format(d, "EEEE, MMMM d"))
                .accessibilityAddTraits(sel ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: offset)
    }
}

// MARK: Macros

/// Calories as an arched row of ticks, then protein (target and floor), carbs and fat.
struct MacroPanel: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var totals: Macros
    var targets: FoodModel.Targets
    var isToday: Bool
    @Environment(\.look) var look
    var body: some View {
        let left = targets.kcal - totals.kcal
        Panel {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(grouped(totals.kcal)).font(typeScale.serifBig).foregroundStyle(look.ink)
                Text("/ \(grouped(targets.kcal)) kcal").font(typeScale.secondary).foregroundStyle(look.mute)
                Spacer()
                Text(left >= 0 ? "\(grouped(left)) left" : "\(grouped(-left)) over")
                    .font(typeScale.label.monospacedDigit()).foregroundStyle(left >= 0 ? look.mute : look.amber)
            }
            Ticks(value: totals.kcal, target: targets.kcal, color: Domain.calories(look), count: 40, height: 12, arch: true).padding(.top, 10)
            VStack(spacing: 14) {
                ProteinRow(value: totals.protein, target: targets.protein, floor: targets.proteinFloor)
                MacroRow(name: "Carbs", value: totals.carbs, target: targets.carbs, color: Domain.carbs(look))
                MacroRow(name: "Fat", value: totals.fat, target: targets.fat, color: Domain.fat(look))
            }
            .padding(.top, 18)
        }
    }
}

/// Protein ticks against the target, with the floor marked under the ticks.
struct ProteinRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var value: Double
    var target: Double
    var floor: Double
    @Environment(\.look) var look
    var body: some View {
        let color = Domain.protein(look)
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(color).frame(width: 7, height: 7).offset(y: -1)
                Text("Protein").font(typeScale.secondary).foregroundStyle(look.ink)
                Text(value >= floor ? "floor met" : "floor \(grouped(floor)) g").font(typeScale.caption).foregroundStyle(value >= floor ? look.good : look.faint)
                Spacer()
                Text("\(Int(value.rounded()))").font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                + Text(" / \(Int(target)) g").font(.system(size: 13 * fontScale).monospacedDigit()).foregroundStyle(look.mute)
            }
            Ticks(value: value, target: target, color: color, count: 44, height: 10)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        let scale = max(target, value)
                        if scale > 0 {
                            Rectangle().fill(look.ink.opacity(0.7)).frame(width: 1.5, height: 16)
                                .offset(x: g.size.width * min(1, floor / scale) - 0.75, y: -3)
                        }
                    }
                }
        }
    }
}

// MARK: Hold to say

/// F1: the big voice target at the bottom of Food. Hold to talk (release logs, slide away cancels), tap for tap-to-talk.
/// Camera, barcode and search sit at its end.
struct SayItBar: View {
    @EdenTypography private var fontScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var pressed = false
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var cancelArmed = false

    var source: CaptureSource { .food(Meal.at(store.clock.now)) }

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "mic.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(look.onAccent)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(holding ? Color(hex: 0xE8754D) : look.accent))
                Text(holding ? "Listening… release to log" : "Hold to say what you ate")
                    .font(.system(size: 15 * fontScale, weight: .medium)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.leading, 9)
            .frame(height: 50)
            .contentShape(Rectangle())
            .scaleEffect(pressed ? 0.98 : 1)
            .gesture(hold)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Say what you ate")
            .accessibilityHint("Touch and hold to talk, or tap to start listening.")
            .accessibilityAction { store.capture.beginListening(source: source) }

            icon("camera", "Photo") { store.ui.openCapture(.photo) }
            icon("barcode.viewfinder", "Scan") { store.ui.openCapture(.scan) }
            icon("magnifyingglass", "Search") { store.ui.openCapture(.search) }
        }
        .padding(.trailing, 6)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.75), value: pressed)
        .sensoryFeedback(.impact(weight: .medium), trigger: holding) { _, new in new }
    }

    func icon(_ s: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: s).font(.system(size: 17)).foregroundStyle(look.mute)
                .frame(width: 40, height: 44).edenTapTarget(width: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    var hold: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                if !pressed {
                    pressed = true
                    holdTask = Task {
                        try? await Task.sleep(for: .milliseconds(240))
                        guard !Task.isCancelled else { return }
                        holding = true
                        store.capture.holdBegan(source: source)
                    }
                }
                if holding {
                    cancelArmed = hypot(v.translation.width, v.translation.height) > 110
                    if store.capture.cancelArmed != cancelArmed { store.capture.cancelArmed = cancelArmed }
                }
            }
            .onEnded { _ in
                holdTask?.cancel()
                if holding { store.capture.holdEnded(cancelled: cancelArmed) }
                else { store.capture.beginListening(source: source) }
                pressed = false; holding = false; cancelArmed = false
            }
    }
}
