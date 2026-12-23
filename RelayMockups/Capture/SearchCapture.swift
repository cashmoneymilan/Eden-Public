import SwiftUI

/// F2: MacroFactor-style search. Saved meals and your most-logged foods first, fuzzy library search as you type,
/// one tap on + adds your last portion, a tap on the row opens the portion wheel with live macros.
/// Used inside the capture sheet (pushed) and from Food's meal + (its own sheet, `onClose`).
struct SearchCapture: View {
    var meal: Meal? = nil
    var onClose: (() -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var query = ""
    @State private var chosenMeal: Meal?
    @State private var portionFood: FoodDef?
    @State private var added: [FoodEntry] = []
    @FocusState private var focused: Bool

    var mealNow: Meal { chosenMeal ?? meal ?? Meal.at(store.clock.now) }
    var q: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            field
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if q.isEmpty { home } else { results }
                }
                .padding(.horizontal, 4).padding(.bottom, added.isEmpty ? 20 : 90)
            }
            .scrollIndicators(.hidden)
            .protoQAScroll()
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 20).padding(.top, onClose == nil ? 4 : 20)
        .overlay(alignment: .bottom) { if !added.isEmpty { addedBar.padding(.horizontal, 16).padding(.bottom, 12).transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: added.count)
        .toolbarBackground(.hidden, for: .navigationBar)
        .background(SheetBackground().ignoresSafeArea())
        .navigationDestination(item: $portionFood) { f in
            SearchPortion(def: f, meal: mealNow) { entry in added.append(entry) }
                .background(SheetBackground())
        }
        .onAppear { if LaunchArgs.value("--search-query") == nil { focused = q.isEmpty && added.isEmpty } else { query = LaunchArgs.value("--search-query")! } }
        .task {
            if Variant.current == .b, let q = LaunchArgs.value("--demo-portion"), let food = FoodLibrary.search(q, boost: store.food.frequency).first {
                try? await Task.sleep(for: .milliseconds(900))
                focused = false
                portionFood = food
            }
            #if DEBUG
            if LaunchArgs.has("--search-portion") {
                try? await Task.sleep(for: .milliseconds(600))
                focused = false
                portionFood = FoodLibrary.search(LaunchArgs.value("--search-query") ?? "", boost: store.food.frequency).first
            }
            #endif
        }
        .onDisappear {
            // Leaving the capture sheet by swipe: still confirm what was added.
            if onClose == nil, !store.ui.showCaptureSheet, !added.isEmpty { let a = added; added = []; store.toastLogged(a) }
        }
    }

    // MARK: Header

    var header: some View {
        HStack(spacing: 10) {
            Text("Search").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
            Spacer()
            Menu {
                ForEach(Meal.diaryOrder) { m in Button(m.title) { chosenMeal = m } }
            } label: {
                HStack(spacing: 5) {
                    Text(mealNow.title).font(.system(size: 15, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(look.ink).padding(.horizontal, 14).frame(height: 36)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .accessibilityLabel("Log to \(mealNow.title)")
            if onClose != nil {
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink).frame(width: 36, height: 36)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Close")
            }
        }
    }

    var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(look.mute)
            TextField("", text: $query, prompt: Text("Eggs, rice, Core Power").foregroundStyle(look.faint))
                .font(TypeScale.body).foregroundStyle(look.ink).focused($focused)
                .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                .onSubmit { if let f = FoodLibrary.search(q, boost: store.food.frequency).first { portionFood = f } }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(look.faint) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 16).frame(height: 48)
        .glassEffect(.regular, in: .capsule)
    }

    // MARK: Lists

    @ViewBuilder
    var home: some View {
        let saved = store.food.savedMealsRanked
        if !saved.isEmpty {
            label("Usuals")
            ForEach(saved.prefix(4)) { m in savedRow(m); Rule() }
        }
        label("You log these most").padding(.top, saved.isEmpty ? 0 : 14)
        ForEach(store.food.rankedFoods(asOf: store.clock.now, limit: 14), id: \.food.id) { r in
            foodRow(r.food, last: r.last, count: r.count)
            Rule()
        }
        Text("Ranked by how often you log them, newer logs counting a little more. + adds your last portion.")
            .font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 12)
    }

    @ViewBuilder
    var results: some View {
        let saved = store.food.savedMealsRanked.filter { $0.name.lowercased().contains(q.lowercased()) }
        let foods = FoodLibrary.search(q, boost: store.food.frequency)
        if !saved.isEmpty {
            label("Usuals")
            ForEach(saved) { m in savedRow(m); Rule() }
        }
        label(foods.isEmpty ? "Nothing in the sample library matches “\(q)”" : "\(foods.count) in the sample library").padding(.top, saved.isEmpty ? 0 : 14)
        ForEach(foods) { f in
            foodRow(f, last: store.food.lastItem(of: f.id), count: Int(store.food.frequency[f.id] ?? 0))
            Rule()
        }
        if foods.isEmpty {
            Text("The prototype's library has \(FoodLibrary.all.count) foods. Try another word, or say it and Eden will estimate.")
                .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
        }
    }

    func label(_ t: String) -> some View {
        Text(t).font(TypeScale.label).foregroundStyle(look.mute).padding(.bottom, 2).padding(.top, 4)
    }

    func savedRow(_ m: SavedMeal) -> some View {
        let mac = m.items.macros
        let n = store.food.approvals(m.key)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(m.name).font(TypeScale.body).foregroundStyle(look.ink).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(m.items.count) items · \(grouped(mac.kcal)) kcal").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                    Text("\(grouped(mac.protein)) g P").font(TypeScale.label.monospacedDigit()).foregroundStyle(Domain.protein(look))
                }
                Text(n >= FoodModel.trustThreshold ? "Approved \(n)× · saves on its own" : "Approved \(n)× · saves on its own after \(FoodModel.trustThreshold)")
                    .font(TypeScale.caption).foregroundStyle(look.faint)
            }
            Spacer()
            plus { add(m.items, title: m.name) }
        }
        .padding(.vertical, 10)
    }

    func foodRow(_ f: FoodDef, last: FoodItem?, count: Int) -> some View {
        let item = last.map { f.id == $0.foodID ? FoodItem(f, qty: $0.qty) : FoodItem(f, qty: f.defaultQty) } ?? FoodItem(f, qty: f.defaultQty)
        return HStack(spacing: 12) {
            Button { focused = false; portionFood = f } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.name).font(TypeScale.body).foregroundStyle(look.ink).lineLimit(1)
                    HStack(spacing: 6) {
                        Text("\(item.amount) · \(grouped(item.kcal)) kcal").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
                        Text("\(grouped(item.protein)) g P").font(TypeScale.label.monospacedDigit()).foregroundStyle(Domain.protein(look))
                    }
                    HStack(spacing: 6) {
                        if f.estimate { Text("Estimate").foregroundStyle(look.amber) }
                        if count > 0 { Text(last != nil ? "Logged \(count)× · last portion" : "Logged \(count)×") }
                        else if let b = f.brand { Text(b) }
                    }
                    .font(TypeScale.caption).foregroundStyle(look.faint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            plus { add([item], title: nil) }
        }
        .padding(.vertical, 10)
    }

    func plus(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accentInk)
                .frame(width: 36, height: 36).background(Circle().fill(look.accentSoft))
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: added.count)
        .accessibilityLabel("Add")
    }

    // MARK: Adding

    func add(_ items: [FoodItem], title: String?) {
        guard let e = store.logFoods(items, meal: mealNow, title: title, toast: false) else { return }
        added.append(e)
    }

    var addedBar: some View {
        let m = added.reduce(Macros()) { $0 + $1.macros }
        let today = store.totalsSoFar(store.todayKey)
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
            VStack(alignment: .leading, spacing: 1) {
                Text(added.count == 1 ? "Added \(added[0].displayTitle)" : "\(added.count) added to \(mealNow.title)")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink).lineLimit(1)
                Text("+\(grouped(m.kcal)) kcal · \(grouped(today.protein)) g protein today")
                    .font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.mute).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Undo") { if let last = added.popLast() { store.unlog(last) } }
                .font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
            Button("Done") { close() }
                .font(.system(size: 15, weight: .medium)).foregroundStyle(look.onPrimary)
                .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(look.primaryFill))
        }
        .buttonStyle(.plain)
        .padding(.leading, 14).padding(.trailing, 8).frame(height: 56)
        .glassEffect(.regular, in: .capsule)
    }

    func close() {
        let a = added
        added = []
        if let onClose { onClose() } else { store.ui.showCaptureSheet = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.toastLogged(a) }
    }
}

/// The portion wheel: last portion preselected, spin or step for another, live macros and protein after this.
struct SearchPortion: View {
    var def: FoodDef
    var meal: Meal
    var onAdd: (FoodEntry) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var options: [Double] = []
    @State private var index = 0

    var qty: Double { options.indices.contains(index) ? options[index] : def.defaultQty }

    var body: some View {
        let item = FoodItem(def, qty: qty)
        let today = store.totalsSoFar(store.todayKey)
        let t = store.todayTargets
        let after = today.protein + item.protein
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Badge(kind: item.source.badge.0, text: item.source.badge.1)
                        if let b = def.brand { Text(b).font(TypeScale.caption).foregroundStyle(look.faint) }
                    }
                    Text(def.name).font(TypeScale.sheetTitle).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                    if let last = store.food.lastItem(of: def.id) {
                        Text("Last time: \(last.amount)").font(TypeScale.subtitle).foregroundStyle(look.mute)
                    }
                }
                if !options.isEmpty {
                    HStack(spacing: 6) {
                        PortionStepper(def: def, qty: Binding(get: { qty }, set: { v in
                            if let i = options.firstIndex(where: { abs($0 - v) < 0.001 }) { index = i }
                            else { options = PortionOptions.list(def, including: v); index = options.firstIndex { abs($0 - v) < 0.001 } ?? index }
                        }))
                        .fixedSize()
                        ThinkingWheel(options: options.map { PortionOptions.label(def, $0) }, selection: $index, width: 220)
                            .frame(height: 170)
                    }
                }
                NutrientGrid(kcal: grouped(item.kcal), p: grouped(item.protein), c: grouped(item.carbs), f: grouped(item.fat))
                Panel(padding: 14, radius: 16) {
                    HStack {
                        Text("Protein after this").font(TypeScale.label).foregroundStyle(look.mute)
                        Spacer()
                        (Text(grouped(after)).font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                         + Text(" / \(grouped(t.protein)) g").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute))
                    }
                    ProteinRowTicks(value: after, before: today.protein, target: t.protein, floor: t.proteinFloor).padding(.top, 8)
                    HStack {
                        Text(after >= t.proteinFloor ? "Floor met" : "\(grouped(t.proteinFloor - after)) g to the \(grouped(t.proteinFloor)) g floor")
                        Spacer()
                        Text("\(grouped(max(0, t.kcal - today.kcal - item.kcal))) kcal left after")
                    }
                    .font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint).padding(.top, 8)
                }
                Button("Log to \(meal.title)") {
                    guard let e = store.logFoods([item], meal: meal, toast: false) else { return }
                    onAdd(e)
                    dismiss()
                }
                .buttonStyle(RelayButton(kind: .primary, full: true))
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
        .onAppear {
            guard options.isEmpty else { return }
            let start = store.food.lastItem(of: def.id)?.qty ?? def.defaultQty
            options = PortionOptions.list(def, including: start)
            index = options.firstIndex { abs($0 - start) < 0.001 } ?? 0
        }
    }
}

/// Protein ticks with what this food adds shown brighter than what's already eaten, and the floor marked.
struct ProteinRowTicks: View {
    var value: Double
    var before: Double
    var target: Double
    var floor: Double
    var count = 44
    @Environment(\.look) var look
    var body: some View {
        let color = Domain.protein(look)
        let scale = max(target, value)
        HStack(spacing: 2.5) {
            ForEach(0..<count, id: \.self) { i in
                let pos = (Double(i) + 0.5) / Double(count) * scale
                Capsule().fill(pos <= before ? color.opacity(0.45) : (pos <= value ? (pos > target ? look.amber : color) : look.track))
            }
        }
        .frame(height: 9)
        .overlay(alignment: .leading) {
            GeometryReader { g in
                Rectangle().fill(look.ink.opacity(0.7)).frame(width: 1.5, height: 15).offset(x: g.size.width * min(1, floor / scale) - 0.75, y: -3)
            }
        }
        .accessibilityElement().accessibilityLabel("\(Int(value)) of \(Int(target)) grams protein after this")
    }
}
