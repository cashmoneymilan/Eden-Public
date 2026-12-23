import SwiftUI

// MARK: Food diary

struct WeekStrip: View {
    @Environment(\.look) var look
    let days = ["W", "T", "F", "S", "S", "M", "T"]
    let nums = [30, 1, 2, 3, 4, 5, 6]
    let state: [Int] = [2, 2, 1, 2, 0, 2, 1] // 2 complete, 1 partial, 0 none
    var body: some View {
        HStack(spacing: 0) {
            ForEach(days.indices, id: \.self) { i in
                let sel = i == 6
                VStack(spacing: 6) {
                    Text(days[i]).font(TypeScale.caption).foregroundStyle(look.faint)
                    Text("\(nums[i])").font(.system(size: 16, weight: sel ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(sel ? look.onPrimary : look.ink)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(sel ? look.primaryFill : .clear))
                    Circle().fill(state[i] == 2 ? Domain.calories(look) : (state[i] == 1 ? look.faint : .clear))
                        .frame(width: 5, height: 5)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct MacroColumn: View {
    var name: String; var value: Double; var target: Double; var color: Color; var unit = "g"
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(TypeScale.caption).foregroundStyle(look.mute)
            Text("\(Int(value))").font(.system(size: 18, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
            + Text("/\(Int(target))").font(.system(size: 12).monospacedDigit()).foregroundStyle(look.faint)
            Ticks(value: value, target: target, color: color, count: 14, height: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FoodLine: View {
    var name: String
    var amount: String
    var kcal: Int
    var badge: (BadgeKind, String)? = nil
    var saving = false
    @Environment(\.look) var look
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(TypeScale.body).foregroundStyle(look.ink).lineLimit(1)
                HStack(spacing: 6) {
                    Text(amount).font(TypeScale.label).foregroundStyle(look.mute)
                    if let badge { Badge(kind: badge.0, text: badge.1).scaleEffect(0.92, anchor: .leading) }
                }
            }
            Spacer()
            if saving {
                HStack(spacing: 6) {
                    BrailleSpinner()
                    Text("Saving…").font(TypeScale.label).foregroundStyle(look.mute)
                }
            } else {
                Text("\(kcal)").font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                + Text(" kcal").font(TypeScale.caption).foregroundStyle(look.mute)
            }
        }
        .padding(.vertical, 11)
    }
}

struct MealBlock<Content: View>: View {
    var title: String
    var kcal: String
    @ViewBuilder var content: Content
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(TypeScale.section).foregroundStyle(look.ink)
                Text(kcal).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
                Spacer()
                Image(systemName: "plus").font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                    .frame(width: 32, height: 32)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 4)
        }
    }
}

struct FoodView: View {
    @Environment(\.look) var look
    var saving: Bool { Mock.current.screen == "saving" }
    var body: some View {
        Page(spacing: 24) {
            PageHeader(title: "Food", subtitle: "Tuesday, October 6 · partial day").appear()
            WeekStrip().appear(0.02)

            Panel {
                CaloriesHero()
                HStack(spacing: 14) {
                    MacroColumn(name: "Protein", value: 128, target: 180, color: Domain.protein(look))
                    MacroColumn(name: "Carbs", value: 152, target: 240, color: Domain.carbs(look))
                    MacroColumn(name: "Fat", value: 51, target: 75, color: Domain.fat(look))
                }
                .padding(.top, 20)
            }
            .appear(0.04)

            MealBlock(title: "Breakfast", kcal: "412 kcal") {
                FoodLine(name: "Oikos Pro yogurt, plain", amount: "150 g", kcal: 104, badge: (.barcode, "Barcode"))
                Rule()
                FoodLine(name: "Blueberries", amount: "80 g", kcal: 46)
                Rule()
                FoodLine(name: "Granola, honey almond", amount: "45 g", kcal: 212)
                Rule()
                FoodLine(name: "Latte, whole milk", amount: "12 oz", kcal: 50)
            }
            .id("meals")

            MealBlock(title: "Lunch", kcal: "820 kcal") {
                FoodLine(name: "Chicken burrito bowl", amount: "1 bowl · double chicken", kcal: 820, badge: (.estimate, "Estimate"), saving: saving)
            }

            MealBlock(title: "Snack", kcal: "408 kcal") {
                FoodLine(name: "Core Power Elite, chocolate", amount: "1 bottle · 414 mL", kcal: 230, badge: (.barcode, "Barcode"))
                Rule()
                FoodLine(name: "Apple, Honeycrisp", amount: "1 medium", kcal: 95)
                Rule()
                FoodLine(name: "Almonds", amount: "14 g", kcal: 83)
            }

            MealBlock(title: "Dinner", kcal: "") {
                HStack {
                    Text("Nothing logged").font(TypeScale.body).foregroundStyle(look.faint)
                    Spacer()
                }
                .padding(.vertical, 11)
            }

            VStack(spacing: 0) {
                NavigationLink(value: Route.kitchen) {
                    Line(symbol: "refrigerator", title: "Kitchen", detail: "2 items expiring · 6 to buy", chevron: true)
                }
                Rule(inset: 34)
                NavigationLink(value: Route.weekly) {
                    Line(symbol: "calendar", title: "Weekly review", detail: "5 of 7 days complete · avg 2,310 kcal", chevron: true)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .relaySurface(radius: 16)
            .buttonStyle(.plain)

            Button("Complete day") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                .padding(.top, 2)
        }

    }
}

struct SavingToast: View {
    var text: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            BrailleSpinner(size: 15)
            Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
            Text("· 4s").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
        }
        .padding(.horizontal, 16).frame(height: 44)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: Add Food sheet

struct AddFoodSheet: View {
    var mode: AddFoodMode
    @State private var tab: AddFoodMode = .search
    @State private var query = ""
    @Environment(\.look) var look

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Add food").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                            Text("Lunch · Tuesday, October 6").font(TypeScale.subtitle).foregroundStyle(look.mute)
                        }
                        Spacer()
                    }
                    Picker("Method", selection: $tab) {
                        Text("Search").tag(AddFoodMode.search)
                        Text("Scan").tag(AddFoodMode.barcode)
                        Text("Describe").tag(AddFoodMode.estimate)
                    }
                    .pickerStyle(.segmented)

                    switch tab {
                    case .search: searchBody
                    case .barcode: SampleBarcodeResult()
                    case .estimate: EstimateReview()
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) {
                if tab != .search {
                    HStack(spacing: 10) {
                        if tab == .estimate { Button("Edit portions") {}.buttonStyle(RelayButton(kind: .secondary, full: true)) }
                        Button(tab == .estimate ? "Log estimate" : "Log to Lunch") {}.buttonStyle(RelayButton(kind: .primary, full: true))
                    }
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 4)
                    .background(SheetBackground().mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3)], startPoint: .top, endPoint: .bottom)))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) {}.tint(look.ink) }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { tab = mode }
        .presentationDetents([.large])
    }

    var searchBody: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(look.mute)
                Text("Search foods").font(TypeScale.body).foregroundStyle(look.faint)
                Spacer()
                Image(systemName: "mic").foregroundStyle(look.mute)
            }
            .padding(.horizontal, 14).frame(height: 46)
            .relaySurface(radius: 14)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Recent", detail: "by how often you log them")
                VStack(spacing: 0) {
                    recent("Oikos Pro yogurt, plain", "150 g · 104 kcal · 17 g protein", .barcode)
                    Rule()
                    recent("Core Power Elite, chocolate", "1 bottle · 230 kcal · 42 g protein", .barcode)
                    Rule()
                    recent("Chicken thigh, grilled", "200 g · 418 kcal · 52 g protein", nil)
                    Rule()
                    recent("Overnight oats (batch, Sun)", "1 jar · 486 kcal · 34 g protein", nil)
                    Rule()
                    recent("Banana", "1 medium · 105 kcal · 1 g protein", nil)
                    Rule()
                    recent("Jasmine rice, cooked", "180 g · 234 kcal · 5 g protein", nil)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Cooked batches")
                VStack(spacing: 0) {
                    recent("Turkey chili", "Made Sunday · 3 portions left · 512 kcal each", nil)
                    Rule()
                    recent("Chicken & rice meal prep", "Made Sunday · 1 portion left · 640 kcal", nil)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    func recent(_ name: String, _ detail: String, _ badge: BadgeKind?) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(TypeScale.body).foregroundStyle(look.ink)
                Text(detail).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
            Spacer()
            Image(systemName: "plus.circle.fill").font(.system(size: 24)).symbolRenderingMode(.palette)
                .foregroundStyle(look.isGlass ? .white : Color(hex: 0x0A0A0A), look.accent)
        }
        .padding(.vertical, 11)
    }
}

struct Viewfinder: View {
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A2724), Color(hex: 0x141312)], startPoint: .top, endPoint: .bottom))
            // product label hint
            RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x3A332D)).frame(width: 190, height: 120).rotationEffect(.degrees(-4))
            HStack(spacing: 1.6) {
                ForEach(0..<34, id: \.self) { i in
                    Rectangle().fill(Color.white.opacity(0.9)).frame(width: [1, 2, 1, 3, 1, 2][i % 6], height: 54)
                }
            }
            .padding(10).background(Color.white.opacity(0.08)).rotationEffect(.degrees(-4))
            // brackets
            Bracket().stroke(look.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).frame(width: 220, height: 110)
            VStack {
                Spacer()
                Text("Hold steady on the barcode").font(TypeScale.label).foregroundStyle(.white.opacity(0.75)).padding(.bottom, 14)
            }
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

nonisolated struct Bracket: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let l: CGFloat = 22
        for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
            p.move(to: CGPoint(x: x, y: y + dy * l)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + dx * l, y: y))
        }
        return p
    }
}

struct NutrientGrid: View {
    var kcal: String; var p: String; var c: String; var f: String
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 0) {
            cell("Calories", kcal, "kcal", Domain.calories(look))
            cell("Protein", p, "g", Domain.protein(look))
            cell("Carbs", c, "g", Domain.carbs(look))
            cell("Fat", f, "g", Domain.fat(look))
        }
    }
    func cell(_ k: String, _ v: String, _ u: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(col).frame(width: 6, height: 6)
                Text(k).font(TypeScale.caption).foregroundStyle(look.mute)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(v).font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                Text(u).font(TypeScale.caption).foregroundStyle(look.mute)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SampleBarcodeResult: View {
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Viewfinder()
            Panel {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Core Power Elite").font(TypeScale.serifMid).foregroundStyle(look.ink)
                        Text("Fairlife · Chocolate · 414 mL").font(TypeScale.label).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Badge(kind: .barcode, text: "Barcode")
                }
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal").font(.system(size: 11)).foregroundStyle(look.good)
                    Text("Matched 0 11111 61217 2 · Open Food Facts, label checked by you Sept 12")
                        .font(TypeScale.caption).foregroundStyle(look.mute)
                }
                .padding(.top, 10)
                Rule().padding(.vertical, 16)
                HStack {
                    Text("Amount").font(TypeScale.body).foregroundStyle(look.ink)
                    Spacer()
                    Text("1 bottle").font(TypeScale.body).foregroundStyle(look.accentInk)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.accentInk)
                }
                Rule().padding(.vertical, 16)
                NutrientGrid(kcal: "230", p: "42", c: "8", f: "3.5")
                Rule().padding(.vertical, 16)
                Text("After this: 1,870 of 2,450 kcal · protein 170 of 180 g")
                    .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            }
        }
    }
}

struct EstimateReview: View {
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("You said").font(TypeScale.caption).foregroundStyle(look.faint)
                Text("“Chipotle chicken bowl, double chicken, no rice, fajita veg, black beans, salsa, cheese and lettuce.”")
                    .font(TypeScale.serifBody).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)

            Panel {
                HStack {
                    Text("Eden's estimate").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Spacer()
                    Badge(kind: .estimate, text: "Estimate")
                }
                Text("From Chipotle's published nutrition. Check the portions you actually had.")
                    .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 4)
                VStack(spacing: 0) {
                    part("Chicken", "2 portions · 8 oz", "360")
                    Rule()
                    part("Black beans", "1 portion · 4 oz", "130")
                    Rule()
                    part("Fajita vegetables", "1 portion", "20")
                    Rule()
                    part("Cheese", "1 portion · 1 oz", "110")
                    Rule()
                    part("Fresh tomato salsa", "1 portion", "25")
                    Rule()
                    part("Romaine lettuce", "1 portion", "5")
                }
                .padding(.top, 8)
                Rule().padding(.vertical, 14)
                NutrientGrid(kcal: "650", p: "72", c: "34", f: "24")
                Text("Likely within ±15%. Counts in totals as an estimate.")
                    .font(TypeScale.caption).foregroundStyle(look.amber).padding(.top, 12)
            }
        }
    }
    func part(_ n: String, _ d: String, _ k: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
            Text(k).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
            + Text(" kcal").font(TypeScale.caption).foregroundStyle(look.mute)
        }
        .padding(.vertical, 9)
    }
}

// MARK: Kitchen

struct KitchenView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "Kitchen", subtitle: "Pantry, groceries and recipes").appear()

            Panel {
                HStack(spacing: 12) {
                    OrbView(state: .working, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ask Eden what to cook").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                        Text("Drafts a recipe from what you have. You approve before it's saved.")
                            .font(TypeScale.label).foregroundStyle(look.mute)
                    }
                }
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Use soon", detail: "next 3 days")
                VStack(spacing: 0) {
                    Line(symbol: "leaf", symbolColor: look.amber, title: "Baby spinach", detail: "Opened Fri · about 150 g left") { Text("Tomorrow").font(TypeScale.label).foregroundStyle(look.amber) }
                    Rule(inset: 34)
                    Line(symbol: "drop", symbolColor: look.mute, title: "Greek yogurt, 2%", detail: "1 tub · 750 g") { Text("Thu").font(TypeScale.label).foregroundStyle(look.mute) }
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Recipes", detail: "4 saved", action: "See all")
                VStack(spacing: 0) {
                    recipe("Turkey chili", "4 portions · 512 kcal · 46 g protein each", "Made Sunday")
                    Rule()
                    recipe("Overnight oats", "5 jars · 486 kcal · 34 g protein each", "Made Sunday")
                    Rule()
                    recipe("Sheet-pan chicken thighs", "4 portions · 418 kcal · 52 g protein each", "Sept 28")
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Shopping list", detail: "6 to buy")
                VStack(spacing: 0) {
                    shop("Chicken thighs, boneless", "2 lb", false)
                    Rule(inset: 34)
                    shop("Eggs, large", "18", false)
                    Rule(inset: 34)
                    shop("Blueberries", "2 pints", false)
                    Rule(inset: 34)
                    shop("Jasmine rice", "5 lb bag", true)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Receipts")
                VStack(spacing: 0) {
                    Line(symbol: "receipt", title: "Whole Foods", detail: "Oct 4 · 23 lines · 2 to match", chevron: true) { Value(text: "$118.40") }
                    Rule(inset: 34)
                    Line(symbol: "receipt", title: "Costco", detail: "Sept 27 · 14 lines", chevron: true) { Value(text: "$204.12") }
                }
                .padding(.horizontal, 4)
            }
        }
    }
    func recipe(_ n: String, _ d: String, _ when: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(n).font(TypeScale.serifBody).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
            Text(when).font(TypeScale.caption).foregroundStyle(look.faint)
        }
        .padding(.vertical, 11)
    }
    func shop(_ n: String, _ q: String, _ done: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 20))
                .foregroundStyle(done ? look.accent : look.faint)
            Text(n).font(TypeScale.body).foregroundStyle(done ? look.faint : look.ink).strikethrough(done, color: look.faint)
            Spacer()
            Text(q).font(TypeScale.label).foregroundStyle(look.mute)
        }
        .padding(.vertical, 10)
    }
}

// MARK: Weekly review

struct WeeklyReviewView: View {
    @Environment(\.look) var look
    let days: [(String, Int?, Int, Bool, Bool)] = [ // label, kcal, protein, complete, proteinHit
        ("Wed, Sept 30", 2380, 186, true, true),
        ("Thu, Oct 1", 2290, 181, true, true),
        ("Fri, Oct 2", 1940, 142, false, false),
        ("Sat, Oct 3", 2610, 175, true, false),
        ("Sun, Oct 4", nil, 0, false, false),
        ("Mon, Oct 5", 2270, 192, true, true),
        ("Tue, Oct 6", 1640, 128, false, false),
    ]
    var body: some View {
        Page {
            DetailHeader(title: "This week", subtitle: "Sept 30 – Oct 6 · logging review").appear()
            HStack(spacing: 12) {
                Panel(padding: 16, radius: 18) {
                    Stat(label: "Complete-day average", value: "2,388", unit: "kcal", note: "Target 2,450")
                }
                Panel(padding: 16, radius: 18) {
                    Stat(label: "Protein floor met", value: "3 of 4", note: "complete days")
                }
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Days")
                VStack(spacing: 0) {
                    ForEach(days.indices, id: \.self) { i in
                        let d = days[i]
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(d.0).font(TypeScale.body).foregroundStyle(look.ink)
                                Spacer()
                                if let k = d.1 {
                                    Text(k.formatted()).font(.system(size: 15).monospacedDigit()).foregroundStyle(look.ink)
                                    + Text(" kcal").font(TypeScale.caption).foregroundStyle(look.mute)
                                } else {
                                    Text("Not logged").font(TypeScale.label).foregroundStyle(look.faint)
                                }
                            }
                            if let k = d.1 {
                                Ticks(value: Double(k), target: 2450, color: d.3 ? Domain.calories(look) : look.faint, count: 46, height: 8)
                                HStack(spacing: 8) {
                                    Text(d.3 ? "Complete" : "Partial").font(TypeScale.caption).foregroundStyle(d.3 ? look.mute : look.faint)
                                    Text("·").foregroundStyle(look.faint)
                                    Text("Protein \(d.2) g").font(TypeScale.caption.monospacedDigit()).foregroundStyle(d.4 ? Domain.protein(look) : look.mute)
                                }
                            }
                        }
                        .padding(.vertical, 12)
                        if i < days.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 4)
            }
            Text("Partial days never count toward averages. This reviews logging, it doesn't change your targets.")
                .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
        }
    }
}

// MARK: Record detail

struct RecordDetailView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 10) {
                DetailHeader(title: "Chicken burrito bowl", subtitle: "Lunch · Tuesday, October 6 at 12:41 PM")
                HStack(spacing: 6) { Badge(kind: .estimate, text: "Estimate"); Badge(kind: .verified, text: "Saved") }
            }
            .appear()

            Panel { NutrientGrid(kcal: "650", p: "72", c: "34", f: "24") }.appear(0.03)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Details")
                VStack(spacing: 0) {
                    kv("Amount", "1 bowl · double chicken, no rice")
                    Rule(); kv("Source", "Eden estimate from Chipotle nutrition")
                    Rule(); kv("You confirmed", "Yes, eaten")
                    Rule(); kv("Counts in totals", "Yes, as an estimate")
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "History")
                VStack(alignment: .leading, spacing: 0) {
                    event("Saved to Life", "12:41 PM · you tapped Save now", true)
                    event("Eden proposed it", "12:40 PM · from your message", false)
                }
                .padding(.horizontal, 4)
            }

            HStack(spacing: 10) {
                Button("Edit") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Remove from diary") {}.buttonStyle(RelayButton(kind: .secondary, full: true, destructive: true))
            }
        }
    }
    func kv(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(TypeScale.body).foregroundStyle(look.mute)
            Spacer(minLength: 20)
            Text(v).font(TypeScale.body).foregroundStyle(look.ink).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 11)
    }
    func event(_ t: String, _ d: String, _ first: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().fill(first ? look.accent : look.faint).frame(width: 9, height: 9).padding(.top, 6)
                if first { Rectangle().fill(look.rule).frame(width: 1, height: 40) }
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            .padding(.bottom, 14)
        }
    }
}
