import SwiftUI

/// Option D · You: Food, Training, Care & plan and Body as four compact summaries. Each pushes to the full page
/// (the same Food, Training, Care and Body pages as Life A).
struct R2YouTab: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 18) {
            PageHeader(title: "You", subtitle: "Food, training, care and body", showOrb: false)
            section("Food", detail: "today") { FoodTab() } card: { foodCard }
            section("Training", detail: "last 30 days") { TrainingTab() } card: { trainingCard }
            section("Care & plan", detail: "today") { CareTab() } card: { careCard }
            section("Body", detail: "this week") { BodyView() } card: { bodyCard }
        }
    }

    func section<D: View, C: View>(_ title: String, detail: String, @ViewBuilder destination: @escaping () -> D, @ViewBuilder card: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, detail: detail)
            NavigationLink { destination() } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) { card() }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .relaySurface(radius: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Cards

    @ViewBuilder var foodCard: some View {
        let t = store.totalsSoFar(store.todayKey), g = store.food.targets
        let meals = Set(store.foodSoFar(store.todayKey).map(\.meal)).count
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(Fmt.n(t.kcal)).font(.system(size: 26, design: .serif)).foregroundStyle(look.ink).monospacedDigit()
            Text("of \(Fmt.n(g.kcal)) kcal").font(TypeScale.secondary).foregroundStyle(look.mute)
            Spacer()
            Text("\(meals) of 4 meals").font(TypeScale.label).foregroundStyle(look.faint)
        }
        Ticks(value: t.kcal, target: g.kcal, color: Domain.calories(look), count: 36, height: 12).padding(.top, 8)
        HStack(spacing: 14) {
            macro("Protein", t.protein, g.proteinFloor, Domain.protein(look))
            macro("Carbs", t.carbs, g.carbs, Domain.carbs(look))
            macro("Fat", t.fat, g.fat, Domain.fat(look))
        }
        .padding(.top, 10)
    }

    func macro(_ name: String, _ v: Double, _ target: Double, _ c: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text(name).font(TypeScale.caption).foregroundStyle(look.mute)
            Text("\(Fmt.n(v))/\(Fmt.n(target))").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.ink)
        }
        .lineLimit(1).fixedSize()
    }

    @ViewBuilder var trainingCard: some View {
        let tr = store.training
        let lift = store.habits.first { $0.name.hasPrefix("Lift") }
        HStack(alignment: .firstTextBaseline) {
            Text(tr.active.map { "\($0.name) in progress" } ?? (tr.nextRoutine.map { "\($0.name) is next" } ?? "No routine"))
                .font(.system(size: 20, design: .serif)).foregroundStyle(look.ink)
            Spacer()
            Text("\(store.sessionsThisWeek) of \(PlanTargets.sessionsPerWeek) this week").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
        }
        if let lift { RoutineBars(marks: lift.marks, height: 12).padding(.top, 10) }
        if let last = tr.finished.first {
            Text("Last: \(last.name), \(store.clock.relativeDay(last.start)) · \(last.doneSets) sets in \(last.minutes) min")
                .font(TypeScale.label).foregroundStyle(look.mute).lineLimit(1).padding(.top, 8)
        }
    }

    @ViewBuilder var careCard: some View {
        let day = store.todayKey
        let n = store.care.commandments.count
        let taken = store.dosesSoFar(day).count
        let sups = store.care.supplements.count
        HStack(spacing: 0) {
            stat("Plan", "\(store.r2PlanDone) of \(n)", "done")
            stat("Supplements", "\(taken) of \(sups)", "taken")
            stat("Check-in", store.care.checkIn(on: day) == nil ? "Tonight" : "Done", store.care.checkIn(on: day) == nil ? "from 8 PM" : "saved")
        }
    }

    func stat(_ label: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(TypeScale.caption).foregroundStyle(look.mute)
            Text(value).font(.system(size: 17, design: .serif)).foregroundStyle(look.ink).monospacedDigit()
            Text(note).font(TypeScale.caption).foregroundStyle(look.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder var bodyCard: some View {
        let a = store.weightAverage(), b = store.weightAverage(endingOffset: -7)
        let wk = store.body.last(7)
        let sleep = wk.map(\.sleepHours).reduce(0, +) / Double(max(1, wk.count))
        let hrv = wk.map(\.hrv).reduce(0, +) / Double(max(1, wk.count))
        HStack(spacing: 0) {
            stat("Weight", a.map { "\(Fmt.one($0)) lb" } ?? "–", (a != nil && b != nil) ? "\(Fmt.delta(a! - b!)) this week" : "7-day avg")
            stat("Sleep", Fmt.hm(sleep), "7-night avg")
            stat("HRV", "\(Fmt.n(hrv)) ms", "7-day avg")
        }
    }
}
