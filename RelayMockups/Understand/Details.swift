import SwiftUI

/// A logged meal, opened from the timeline or the food diary. Read-only, with Remove (undoable).
struct MealDetailView: View {
    var entryID: UUID
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let e = store.food.entries.first(where: { $0.id == entryID }) {
            let m = e.macros
            Page(spacing: 20) {
                DetailHeader(title: e.displayTitle, subtitle: "\(e.meal.title) · \(store.clock.relativeDay(e.time)), \(Clock.time(e.time))").appear()
                Panel(padding: 16) {
                    Grid(horizontalSpacing: 14) {
                        GridRow {
                            MiniStat(label: "Calories", value: Fmt.n(m.kcal), color: Domain.calories(look))
                            MiniStat(label: "Protein", value: Fmt.n(m.protein), unit: "g", color: Domain.protein(look))
                            MiniStat(label: "Carbs", value: Fmt.n(m.carbs), unit: "g", color: Domain.carbs(look))
                            MiniStat(label: "Fat", value: Fmt.n(m.fat), unit: "g", color: Domain.fat(look))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: "Items")
                    VStack(spacing: 0) {
                        ForEach(e.items) { item in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(TypeScale.body).foregroundStyle(look.ink)
                                    HStack(spacing: 6) {
                                        Text(item.amount).font(TypeScale.label).foregroundStyle(look.mute)
                                        Badge(kind: item.source.badge.0, text: item.source.badge.1).scaleEffect(0.9, anchor: .leading)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(Fmt.n(item.kcal)) kcal").font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                                    Text("\(Fmt.n(item.protein)) g protein").font(TypeScale.caption.monospacedDigit()).foregroundStyle(Domain.protein(look))
                                }
                            }
                            .padding(.vertical, 11)
                            Rule()
                        }
                    }
                    .padding(.horizontal, 4)
                }
                if let heard = e.heard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("You said").font(TypeScale.label).foregroundStyle(look.mute)
                        Text("“\(heard)”").font(.system(size: 18, design: .serif)).foregroundStyle(look.ink)
                    }
                    .padding(.horizontal, 4)
                }
                Button("Remove from diary", role: .destructive) { remove(e) }
                    .buttonStyle(RelayButton(kind: .secondary, full: true, destructive: true))
            }
        } else {
            Page { DetailHeader(title: "Meal removed", subtitle: nil) }
        }
    }

    func remove(_ e: FoodEntry) {
        guard let applied = store.chat.perform(.removeFoodEntry(e.id)) else { return }
        store.capture.showToast(Toast(title: "Removed \(e.meal.title.lowercased())", detail: "\(Fmt.n(e.macros.kcal)) kcal",
                                      undo: applied.undo))
        dismiss()
    }
}

/// A finished workout, read-only.
struct WorkoutDetailView: View {
    var workout: Workout
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        let w = workout
        Page(spacing: 20) {
            DetailHeader(title: w.name, subtitle: "\(store.clock.relativeDay(w.start)), \(Clock.time(w.start)) · \(w.minutes) min · \(w.doneSets) sets").appear()
            if w.volume > 0 {
                Text("Volume \(store.weightUnit.show(w.volume))").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
            }
            ForEach(w.exercises) { ex in
                VStack(alignment: .leading, spacing: 4) {
                    SectionHeader(title: ex.name, detail: ex.note)
                    VStack(spacing: 0) {
                        ForEach(Array(ex.sets.filter(\.done).enumerated()), id: \.element.id) { i, s in
                            HStack {
                                Text(s.warmup ? "Warm-up" : "Set \(ex.sets.filter { $0.done && !$0.warmup }.firstIndex(of: s).map { $0 + 1 } ?? i + 1)")
                                    .font(TypeScale.secondary).foregroundStyle(look.mute)
                                Spacer()
                                Text(s.text(unit: store.weightUnit)).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                            }
                            .padding(.vertical, 9)
                            Rule()
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
    }
}
