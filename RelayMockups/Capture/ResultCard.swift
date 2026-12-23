import SwiftUI

/// The result of a capture: what was heard, then the card (or the editor, or "didn't catch that").
struct ResultArea: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let capture = store.capture
        if let d = capture.draft {
            VStack(alignment: .leading, spacing: 12) {
                if !d.heard.isEmpty {
                    Text("“\(d.heard)”")
                        .font(.system(size: 16, design: .serif)).foregroundStyle(look.mute)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 6)
                }
                if d.isEmpty {
                    NothingCaughtCard(draft: d)
                } else if capture.editing {
                    DraftEditor()
                } else {
                    ResultCard(draft: d)
                }
            }
        }
    }
}

/// The card itself, built on `LogCard`.
struct ResultCard: View {
    var draft: CaptureDraft
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var capture: CaptureController { store.capture }

    var body: some View {
        let d = draft
        LogCard(destination: destination, symbol: symbol, title: title, detail: d.note ?? detail,
                items: items, nutrients: nutrients, badge: nil, trust: trust,
                mode: mode, approveLabel: approveLabel, needsReason: needsReason,
                onStop: { capture.stopCountdown() },
                onSaveNow: { capture.approve() },
                onEdit: {
                    if capture.needsWorkoutChoice { capture.logLooseSets() }
                    else if d.foods.isEmpty { capture.beginTyping(prefill: d.heard) }
                    else { capture.edit() }
                },
                onApprove: { capture.needsWorkoutChoice ? capture.startWorkoutAndLog() : capture.approve() },
                onDiscard: { capture.discard() },
                secondaryLabel: capture.needsWorkoutChoice ? "Single set" : (d.foods.isEmpty ? "Change" : "Edit"))
    }

    var mode: LogCard.Mode {
        if let left = capture.countdownLeft {
            return .countdown(Int(left.rounded(.up)), left / capture.countdownTotal)
        }
        return .approve
    }

    var symbol: String {
        if !draft.foods.isEmpty { return "fork.knife" }
        if !draft.sets.isEmpty { return "dumbbell" }
        if !draft.supplements.isEmpty { return "pills" }
        if draft.weight != nil { return "scalemass" }
        return "heart.text.square"
    }

    var destination: String {
        let time = Clock.time(draft.mealTime)
        if !draft.foods.isEmpty { return "Log to \(draft.meal.title) · \(time)" }
        if !draft.sets.isEmpty {
            if let w = store.training.active { return "Log to \(w.name)" }
            return "No workout running"
        }
        if !draft.supplements.isEmpty { return "Supplements · \(time)" }
        if draft.weight != nil { return "Weigh-in · \(time)" }
        return "Tonight's check-in"
    }

    var title: String {
        if let u = draft.usualName { return u }
        if !draft.foods.isEmpty { return draft.foods.summary }
        if !draft.sets.isEmpty {
            let s0 = draft.sets[0]
            let said = "\(s0.weight.map { store.weightUnit.show($0) } ?? "Bodyweight") × \(s0.reps)"
            let name = s0.exercise ?? currentExercise
            if draft.sets.count > 1 { return "\(draft.sets.count) sets" + (name.map { " · \($0)" } ?? "") }
            return name ?? said
        }
        var parts: [String] = draft.supplements.map(\.supplement.name)
        if let w = draft.weight { parts.append("\(store.weightUnit.show(w))") }
        if !draft.feelings.isEmpty { parts.append(parts.isEmpty ? "How you feel" : "how you feel") }
        return parts.count <= 1 ? (parts.first ?? "How you feel") : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    var detail: String? {
        if draft.usualName != nil { return draft.foods.summary }
        if !draft.sets.isEmpty, store.training.active == nil, let r = store.training.nextRoutine {
            return "Start \(r.name) and log it there, or keep it as a single set."
        }
        if !draft.feelings.isEmpty && draft.foods.isEmpty && draft.supplements.isEmpty && draft.sets.isEmpty && draft.weight == nil { return "Scores from your words. Change the words to adjust them." }
        return nil
    }

    var currentExercise: String? {
        guard let w = store.training.active, let i = w.currentExerciseIndex else { return nil }
        return w.exercises[i].name
    }

    var items: [LogItem] {
        var out: [LogItem] = draft.foods.map { f in
            LogItem(name: f.name, amount: f.amount, kcal: Int(f.kcal.rounded()), protein: Int(f.protein.rounded()), badge: f.source.badge)
        }
        let hasOthers = !draft.foods.isEmpty
        for s in draft.sets {
            let name = s.exercise ?? currentExercise ?? "Set"
            let last = store.training.lastPerformance(of: name)?.1.topSet
            out.append(LogItem(name: hasOthers || draft.sets.count > 1 ? name : "Weight × reps",
                               amount: last.map { "Last time \($0.text)" } ?? "Said “\(s.said)”",
                               kcal: 0, protein: 0,
                               trailing: "\(s.weight.map { store.weightUnit.show($0) } ?? "Bodyweight") × \(s.reps)"))
        }
        for s in draft.supplements {
            out.append(LogItem(name: s.supplement.name, amount: s.dose ?? s.supplement.dose, kcal: 0, protein: 0,
                               trailing: Clock.time(draft.mealTime), trailingDetail: s.dose != nil && s.dose != s.supplement.dose ? "Usual \(s.supplement.dose)" : nil))
        }
        for f in draft.feelings {
            out.append(LogItem(name: f.kind.title, amount: f.quote.map { "“\($0)”" } ?? "", kcal: 0, protein: 0,
                               trailing: "\(f.value) of 5", trailingDetail: f.kind.word(f.value)))
        }
        if let w = draft.weight {
            let avg = store.body.weightAverage.last?.value
            out.append(LogItem(name: "Morning weight", amount: avg.map { "7-day average " + store.weightUnit.show($0) } ?? "", kcal: 0, protein: 0,
                               trailing: "\(store.weightUnit.show(w))"))
        }
        return out
    }

    var nutrients: (String, String, String, String)? {
        guard draft.foods.count > 1 else { return nil }
        let m = draft.foods.macros
        return ("\(Int(m.kcal.rounded()))", "\(Int(m.protein.rounded()))", "\(Int(m.carbs.rounded()))", "\(Int(m.fat.rounded()))")
    }

    var trust: String? {
        guard draft.onlyFood else { return nil }
        if !draft.allowsAutoSave { return "Photo estimates always ask first" }
        let n = store.food.approvals(draft.key)
        if n >= FoodModel.trustThreshold { return "You've approved this meal \(n) times · it now auto-saves" }
        if n == 0 { return "Approve this meal \(FoodModel.trustThreshold) times and it saves on its own" }
        return "Approved \(n) of \(FoodModel.trustThreshold) times · auto-saves after \(FoodModel.trustThreshold)"
    }

    var needsReason: String {
        if !draft.allowsAutoSave { return "Estimate · needs your OK" }
        if draft.onlyFood { return store.food.approvals(draft.key) == 0 ? "New meal · needs your OK" : "Needs your OK" }
        if capture.needsWorkoutChoice { return "No workout running" }
        return "Needs your OK"
    }

    var approveLabel: String {
        if capture.needsWorkoutChoice { return "Start \(store.training.nextRoutine?.name ?? "workout")" }
        if draft.onlyFood { return "Log \(draft.meal.title.lowercased())" }
        if !draft.sets.isEmpty && draft.foods.isEmpty && draft.supplements.isEmpty { return draft.sets.count == 1 ? "Log set" : "Log sets" }
        if !draft.feelings.isEmpty && draft.foods.isEmpty && draft.sets.isEmpty && draft.supplements.isEmpty { return "Add" }
        return "Log it"
    }
}

/// "I didn't catch a food in that" + type to fix.
struct NothingCaughtCard: View {
    var draft: CaptureDraft
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(look.amber).frame(width: 7, height: 7)
                Text("Nothing logged").font(TypeScale.label).foregroundStyle(look.amber)
            }
            Text("I didn't catch a food in that").font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
            Text(draft.leftovers.isEmpty
                 ? "Try a food and an amount, like “2 eggs and toast”, a set like “185 for 8”, or how you feel."
                 : "Not in the sample library: \(draft.leftovers.prefix(4).joined(separator: ", ")). Type it differently, or search the library.")
                .font(TypeScale.secondary).foregroundStyle(look.mute).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
            Rule().padding(.vertical, 16)
            HStack(spacing: 10) {
                Button("Discard") { store.capture.discard() }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Type to fix") { store.capture.beginTyping(prefill: draft.heard) }.buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }
        .padding(18)
        .relaySurface(radius: 22)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.amber.opacity(0.55), lineWidth: 1))
    }
}

/// Edit: amounts, meal, remove items, or change the words.
struct DraftEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look

    var body: some View {
        let capture = store.capture
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Edit").font(TypeScale.label).foregroundStyle(look.mute)
                Spacer()
                if capture.draft?.foods.isEmpty == false {
                    Menu {
                        ForEach(Meal.allCases) { m in
                            Button(m.title) { capture.draft?.meal = m }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(capture.draft?.meal.title ?? "")
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(look.accentInk)
                    }
                }
            }
            VStack(spacing: 0) {
                let foods = capture.draft?.foods ?? []
                ForEach(Array(foods.enumerated()), id: \.element.id) { i, f in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name).font(TypeScale.body).foregroundStyle(look.ink)
                            Text("\(f.amount) · \(Int(f.kcal.rounded())) kcal · \(Int(f.protein.rounded())) g P")
                                .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        }
                        Spacer()
                        stepButton("minus") { change(i, by: -1) }
                        stepButton("plus") { change(i, by: 1) }
                    }
                    .padding(.vertical, 10)
                    if i < foods.count - 1 { Rule() }
                }
            }
            .padding(.top, 6)
            Button {
                capture.beginTyping(prefill: capture.draft?.heard ?? "")
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "character.cursor.ibeam").font(.system(size: 13))
                    Text("Change the words")
                }
                .font(.system(size: 15)).foregroundStyle(look.accentInk)
            }
            .padding(.top, 12)
            Rule().padding(.vertical, 16)
            HStack(spacing: 10) {
                Button("Discard") { capture.discard() }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Done") { capture.doneEditing() }.buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }
        .padding(18)
        .relaySurface(radius: 22)
    }

    func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.ink)
                .frame(width: 34, height: 34)
                .background(Circle().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.16)))
        }
        .buttonStyle(.plain)
    }

    /// One step up or down; stepping below the smallest amount removes the item.
    func change(_ i: Int, by dir: Double) {
        guard var d = store.capture.draft, d.foods.indices.contains(i) else { return }
        let f = d.foods[i]
        let def = f.foodID.flatMap { FoodLibrary.food($0) }
        let step = def?.unit == "g" ? 25.0 : (f.qty <= 1 ? 0.5 : 1)
        let next = f.qty + dir * step
        if next <= 0 { d.foods.remove(at: i) } else { d.foods[i] = f.with(qty: next) }
        d.usualName = nil
        store.capture.draft = d
    }
}
