import SwiftUI

/// Food's bottom accessory in the voice-first concept: one big "hold to say it" target.
struct SayItAccessory: View {
    var text = "Hold to say what you ate"
    @Environment(\.look) var look
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "mic.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(look.onAccent)
                .frame(width: 30, height: 30).background(Circle().fill(look.accent))
            Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
            Spacer()
            Image(systemName: "camera").font(.system(size: 16)).foregroundStyle(look.mute)
            Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(look.mute).padding(.leading, 10)
        }
        .padding(.horizontal, 12)
    }
}

/// Dimmed page with a bottom-anchored card, used by several capture steps.
struct DimBottom<Card: View>: View {
    var dim = 0.78
    @ViewBuilder var card: Card
    @Environment(\.look) var look
    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea().opacity(0.9)
            look.bg.opacity(dim).ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                card
            }
            .padding(.horizontal, 14).padding(.bottom, 24)
            .appear()
        }
    }
}

// MARK: F1 Voice-first log

struct FoodVoiceConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            AppShell(selected: 1, accessory: AnyView(SayItAccessory())) { FoodView() }
            switch step {
            case 1:
                DimBottom {
                    VStack(spacing: 18) {
                        ListeningPanel(prompt: "Listening · Breakfast",
                                       settled: "Two scrambled eggs, two slices of sourdough with butter,",
                                       live: "and a black coffee",
                                       elapsed: "0:07",
                                       hint: "Release to log · drag down to cancel")
                        ZStack {
                            HoldRings(size: 64)
                            Image(systemName: "mic.fill").font(.system(size: 24, weight: .medium)).foregroundStyle(.white)
                                .frame(width: 72, height: 72).background(Circle().fill(Color(hex: 0xE8754D)))
                        }
                        .frame(height: 100)
                    }
                    .padding(.bottom, 40)
                }
            case 2:
                DimBottom {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("“Two scrambled eggs, two slices of sourdough with butter, and a black coffee.”")
                            .font(.system(size: 16, design: .serif)).foregroundStyle(look.mute)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                        LogCard(destination: "Breakfast", title: "Eggs, sourdough, coffee",
                                items: [LogItem(name: "Scrambled eggs", amount: "2 large", kcal: 182, protein: 12, badge: (.verified, "USDA")),
                                        LogItem(name: "Sourdough", amount: "2 slices · 64 g", kcal: 170, protein: 7, badge: (.estimate, "Estimate")),
                                        LogItem(name: "Butter", amount: "1 tsp · 5 g", kcal: 34, protein: 0, flag: "You said “with butter”: assumed 1 tsp"),
                                        LogItem(name: "Black coffee", amount: "12 oz", kcal: 2, protein: 0)],
                                nutrients: ("388", "19", "35", "19"),
                                trust: "Approve this meal 5 times and it saves on its own",
                                mode: .approve, approveLabel: "Log breakfast", needsReason: "New meal · needs your OK")
                    }
                }
            default:
                DimBottom {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("A week later, 7:58 AM · “The usual eggs and toast.”")
                            .font(.system(size: 16, design: .serif)).foregroundStyle(look.mute).padding(.horizontal, 6)
                        LogCard(destination: "Log to Breakfast", title: "Eggs, sourdough, coffee",
                                detail: "Your eggs-and-sourdough breakfast · 4 items",
                                nutrients: ("388", "19", "35", "19"),
                                trust: "You've approved this meal 5 times · it now auto-saves",
                                mode: .countdown(4, 0.8))
                    }
                }
            }
        }
    }
}

// MARK: F2 Fast search

struct FoodSearchConcept: View {
    var step: Int
    var body: some View {
        AppShell(selected: 1) { FoodView() }
            .autoSheet([.large]) { FastSearchSheet(step: step) }
    }
}

struct FastSearchSheet: View {
    var step: Int
    @State private var wheel = 2
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                HStack(spacing: 6) {
                    Text("Breakfast").font(.system(size: 15, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(look.ink).padding(.horizontal, 14).frame(height: 36).glassEffect(.regular, in: .capsule)
                Spacer()
                if step == 2 {
                    Text("Tap 2 of 3").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                Image(systemName: step == 1 ? "xmark" : "chevron.left").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
                    .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: .circle)
            }
            if step == 1 { search } else { portion }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 20).padding(.top, 20)
    }

    var search: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(look.mute)
                Text("oik").font(TypeScale.body).foregroundStyle(look.ink)
                + Text("|").foregroundStyle(look.accentInk)
                Spacer()
                Image(systemName: "barcode.viewfinder").foregroundStyle(look.mute)
            }
            .padding(.horizontal, 16).frame(height: 46)
            .background(Capsule().fill(look.raise))
            Picker("", selection: .constant(0)) {
                Text("Best match").tag(0); Text("Favourites").tag(1); Text("My foods").tag(2)
            }
            .pickerStyle(.segmented)
            VStack(spacing: 0) {
                result("Oikos Pro Yogurt, plain", "1 cup · 170 g", "140", "25", (.barcode, "Barcode"), "Logged 31×", hit: true)
                Rule()
                result("Oikos Pro Drink, vanilla", "1 bottle · 296 mL", "140", "25", (.barcode, "Barcode"), "Logged 9×")
                Rule()
                result("Oikos Triple Zero, mixed berry", "1 cup · 150 g", "100", "15", (.barcode, "Barcode"), nil)
                Rule()
                result("Oikos Pro Yogurt, vanilla", "1 cup · 170 g", "160", "23", nil, nil)
            }
            Text("Ranked by how often and how recently you log them.")
                .font(TypeScale.caption).foregroundStyle(look.faint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Saved meals").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 10)
                result("Usual breakfast", "4 items", "412", "38", nil, "Logged 23×")
                Rule()
                result("Chicken bowl, double chicken", "Chipotle", "650", "72", (.estimate, "Estimate"), "Logged 11×")
            }
            HStack {
                Text("Tap 1 of 3").font(TypeScale.caption).foregroundStyle(look.faint)
                Spacer()
            }
        }
    }

    func result(_ n: String, _ d: String, _ k: String, _ p: String, _ b: (BadgeKind, String)?, _ freq: String?, hit: Bool = false) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(d) · \(k) kcal").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                    Text("\(p) g P").font(TypeScale.label.monospacedDigit()).foregroundStyle(Domain.protein(look))
                }
                if let freq { Text(freq).font(TypeScale.caption).foregroundStyle(look.faint) }
            }
            Spacer()
            Image(systemName: "plus").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(hit ? look.onAccent : look.accentInk)
                .frame(width: 34, height: 34)
                .background(Circle().fill(hit ? look.accent : look.accentSoft))
        }
        .padding(.vertical, 11)
        .padding(.horizontal, hit ? 10 : 0)
        .background { if hit { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(look.raise) } }
    }

    var portion: some View {
        let opts = ["½ cup · 85 g", "¾ cup · 128 g", "1 cup · 170 g", "1¼ cups · 213 g", "1½ cups · 255 g"]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Badge(kind: .barcode, text: "Barcode")
                    Text("Danone label · checked Sept 12").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                Text("Oikos Pro Yogurt, plain").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
            }
            ThinkingWheel(options: opts, selection: $wheel, width: 260)
                .frame(height: 190)
            NutrientGrid(kcal: "140", p: "25", c: "9", f: "0")
            Panel(padding: 14, radius: 16) {
                HStack {
                    Text("After this").font(TypeScale.label).foregroundStyle(look.mute)
                    Spacer()
                    (Text("63").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                     + Text(" / 180 g protein").font(TypeScale.label).foregroundStyle(look.mute))
                }
                Ticks(value: 63, target: 180, color: Domain.protein(look), count: 44, height: 9).padding(.top, 8)
            }
            Button("Log to Breakfast") {}.buttonStyle(RelayButton(kind: .primary, full: true)).padding(.top, 4)
            Text("Tap 3 of 3. Your last portion is preselected; spin for another.")
                .font(TypeScale.caption).foregroundStyle(look.faint)
        }
    }
}

// MARK: F3 Photo of plate

struct FoodPhotoConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        if step == 1 {
            CameraPlate().statusBarHidden(true)
        } else {
            AppShell(selected: 1) { FoodView() }
                .autoSheet([.large]) { PhotoReviewSheet() }
        }
    }
}

/// An illustrated plate in a camera frame (sample, not a photo).
struct PlateIllustration: View {
    var body: some View {
        ZStack {
            Ellipse().fill(RadialGradient(colors: [Color(hex: 0xEDEAE4), Color(hex: 0xC9C4BB)], center: .center, startRadius: 40, endRadius: 190))
                .frame(width: 360, height: 330)
                .shadow(color: .black.opacity(0.6), radius: 26, y: 18)
            Ellipse().strokeBorder(Color.white.opacity(0.5), lineWidth: 2).frame(width: 300, height: 272)
            // rice
            ZStack {
                ForEach(0..<70, id: \.self) { i in
                    let a = Double(i) * 2.4, r = Double(i % 13) * 6.2
                    Capsule().fill(Color(hex: i % 3 == 0 ? 0xF7F3EA : 0xE9E2D2))
                        .frame(width: 11, height: 4.5)
                        .rotationEffect(.degrees(Double(i * 37)))
                        .offset(x: cos(a) * r * 1.1, y: sin(a) * r * 0.8)
                }
            }
            .offset(x: -68, y: 46)
            // salmon
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xF08F62), Color(hex: 0xD8673E), Color(hex: 0xB9542F)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    VStack(spacing: 9) { ForEach(0..<5, id: \.self) { _ in Capsule().fill(Color(hex: 0xFFD2B5, 0.55)).frame(height: 3) } }
                        .padding(.horizontal, 18).rotationEffect(.degrees(-18))
                }
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .frame(width: 168, height: 88)
                .rotationEffect(.degrees(-12))
                .offset(x: 30, y: -58)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
            // broccoli
            ZStack {
                ForEach(0..<9, id: \.self) { i in
                    let a = Double(i) * 0.9
                    Circle().fill(RadialGradient(colors: [Color(hex: 0x5E9B45), Color(hex: 0x2F5E25)], center: .topLeading, startRadius: 2, endRadius: 26))
                        .frame(width: 34 + Double(i % 3) * 6, height: 34 + Double(i % 3) * 6)
                        .offset(x: cos(a) * 26, y: sin(a) * 20)
                }
            }
            .offset(x: 82, y: 58)
        }
    }
}

struct CameraPlate: View {
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2B2420), Color(hex: 0x15110F)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            RadialGradient(colors: [Color(hex: 0x6B5646, 0.55), .clear], center: .center, startRadius: 0, endRadius: 420).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).glassEffect(.regular, in: .circle)
                    Spacer()
                    Text("Breakfast").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 36).glassEffect(.regular, in: .capsule)
                    Spacer()
                    Image(systemName: "bolt.slash").font(.system(size: 16)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).glassEffect(.regular, in: .circle)
                }
                .padding(.horizontal, 18).padding(.top, 10)
                Spacer()
                ZStack {
                    PlateIllustration()
                    label("Salmon", x: 34, y: -118)
                    label("Rice", x: -92, y: 108)
                    label("Broccoli", x: 104, y: 120)
                    ForEach(0..<4, id: \.self) { i in
                        Corner().stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 34, height: 34)
                            .scaleEffect(x: i % 2 == 0 ? 1 : -1, y: i < 2 ? 1 : -1)
                            .offset(x: i % 2 == 0 ? -190 : 190, y: i < 2 ? -200 : 200)
                    }
                }
                .frame(height: 420)
                Spacer()
                Text("Hold steady · 3 foods found").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 14).frame(height: 32).glassEffect(.regular, in: .capsule)
                HStack(spacing: 22) {
                    Text("Label").foregroundStyle(.white.opacity(0.55))
                    Text("Plate").foregroundStyle(Color(hex: 0xF2C14E)).fontWeight(.semibold)
                    Text("Receipt").foregroundStyle(.white.opacity(0.55))
                }
                .font(.system(size: 14)).padding(.top, 20)
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4).frame(width: 82, height: 82)
                    Circle().fill(.white).frame(width: 68, height: 68)
                }
                .padding(.top, 16).padding(.bottom, 20)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    func label(_ t: String, x: CGFloat, y: CGFloat) -> some View {
        HStack(spacing: 6) {
            Circle().fill(.white).frame(width: 6, height: 6)
            Text(t).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
        }
        .padding(.horizontal, 11).frame(height: 30).glassEffect(.regular, in: .capsule)
        .offset(x: x, y: y)
    }
}

struct PhotoReviewSheet: View {
    @Environment(\.look) var look
    struct Part { var name: String; var range: String; var kcal: (Int, Int); var p: (Int, Int); var lo: Double; var hi: Double; var flag: String? = nil }
    let parts = [
        Part(name: "Salmon fillet", range: "140–180 g", kcal: (290, 370), p: (31, 40), lo: 0.36, hi: 0.52),
        Part(name: "White rice", range: "150–220 g", kcal: (195, 285), p: (4, 6), lo: 0.24, hi: 0.4),
        Part(name: "Broccoli", range: "80–110 g", kcal: (28, 38), p: (2, 3), lo: 0.03, hi: 0.06),
        Part(name: "Cooking oil", range: "0–1 tbsp", kcal: (0, 120), p: (0, 0), lo: 0.0, hi: 0.17, flag: "Can't see oil. Was it pan-fried?"),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    PlateIllustration().scaleEffect(0.2).frame(width: 74, height: 68)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x241E1A)))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Badge(kind: .estimate, text: "Photo estimate")
                        Text("Salmon, rice, broccoli").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("513–813").font(TypeScale.serifBig).foregroundStyle(look.ink)
                        Text("kcal").font(TypeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Text("37–49 g protein").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(Domain.protein(look))
                    }
                    Text("Photos can't weigh food, so each item is a range. The middle is logged unless you change it.")
                        .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(parts.indices, id: \.self) { i in
                        partRow(parts[i])
                        if i < parts.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
                .relaySurface(radius: 18)
                HStack(spacing: 10) {
                    Button("Weigh it") {}.buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button("Log middle · 663") {}.buttonStyle(RelayButton(kind: .primary, full: true))
                }
                Text("Photo estimates always wait for you; they never auto-save.")
                    .font(TypeScale.caption).foregroundStyle(look.faint)
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }

    func partRow(_ p: Part) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.name).font(TypeScale.body).foregroundStyle(look.ink)
                Text(p.range).font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                Spacer()
                Text("\(p.kcal.0)–\(p.kcal.1)").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.ink)
                + Text(" kcal").font(TypeScale.caption).foregroundStyle(look.mute)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(look.track).frame(height: 6)
                    Capsule().fill(look.amber.opacity(0.55))
                        .frame(width: max(8, g.size.width * (p.hi - p.lo)), height: 6)
                        .offset(x: g.size.width * p.lo)
                    Circle().fill(look.ink).frame(width: 11, height: 11)
                        .offset(x: g.size.width * (p.lo + p.hi) / 2 - 5.5)
                }
            }
            .frame(height: 11)
            if let f = p.flag {
                HStack(spacing: 5) {
                    Image(systemName: "questionmark.circle").font(.system(size: 11, weight: .medium))
                    Text(f).font(TypeScale.caption)
                    Spacer()
                    Text("Yes · No").font(.system(size: 12, weight: .medium)).foregroundStyle(look.accentInk)
                }
                .foregroundStyle(look.amber)
            }
        }
        .padding(.vertical, 12)
    }
}

// MARK: F4 Weekly coach check-in (adaptive targets)

struct FoodCheckInConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        AppShell(selected: 1) {
            Page(spacing: 22) {
                PageHeader(title: "Check-in", subtitle: "Week of Sep 29 – Oct 5 · Tuesday morning").appear()
                if step == 1 { overview } else { proposal }
            }
        }
    }

    var overview: some View {
        VStack(alignment: .leading, spacing: 22) {
            Panel {
                HStack(alignment: .firstTextBaseline) {
                    Text("Weight trend").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                    Spacer()
                    Text("7-day average").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("179.1").font(TypeScale.serifBig).foregroundStyle(look.ink)
                    Text("lb").font(TypeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("▼ 0.6 lb this week").font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                        Text("Goal ▼ 0.75 lb a week").font(TypeScale.caption).foregroundStyle(look.mute)
                    }
                }
                WeightChart(raw: Sample.weight.suffix(42).map { $0 }, avg: Sample.weightAvg.suffix(42).map { $0 }, height: 140).padding(.top, 10)
                Text("Dots are daily weigh-ins; the line is what Life judges.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.top, 8)
            }
            Panel {
                Text("Days used").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                HStack(spacing: 0) {
                    ForEach(Array(zip(["M", "T", "W", "T", "F", "S", "S"], [2, 2, 1, 2, 2, 2, 2]).enumerated()), id: \.offset) { i, d in
                        VStack(spacing: 6) {
                            ZStack {
                                Circle().fill(d.1 == 2 ? look.accent : .clear)
                                Circle().strokeBorder(d.1 == 2 ? .clear : look.faint, style: StrokeStyle(lineWidth: 1.3, dash: [3, 3]))
                                if d.1 == 2 { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(look.onAccent) }
                            }
                            .frame(width: 30, height: 30)
                            Text(d.0).font(TypeScale.caption).foregroundStyle(look.mute)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 14)
                Text("6 complete days. Wednesday was partial (no dinner logged), so it isn't used.")
                    .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 12).fixedSize(horizontal: false, vertical: true)
            }
            Panel(padding: 16) {
                Line(symbol: "flame", symbolColor: Domain.calories(look), title: "Average intake", detail: "6 complete days") { Value(text: "2,410", unit: "kcal") }
                Rule(inset: 34)
                Line(symbol: "bolt.heart", symbolColor: look.mute, title: "Expenditure estimate", detail: "Intake + weight trend · ▲ 40") { Value(text: "2,710", unit: "kcal") }
                Rule(inset: 34)
                Line(symbol: "fork.knife", symbolColor: Domain.protein(look), title: "Protein floor", detail: "Hit on 5 of 6 days") { Value(text: "184", unit: "g avg") }
            }
            Button("See Eden's proposal") {}.buttonStyle(RelayButton(kind: .primary, full: true))
        }
    }

    var proposal: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("You're losing a little slower than you asked for. Saturday's 3,050 kcal is in the average and it's fine; nothing to make up. A small trim keeps you on pace without touching protein.")
                .font(.system(size: 20, design: .serif)).foregroundStyle(look.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            FlowChips(items: [("scalemass", "Weight · 42 days"), ("fork.knife", "6 complete days"), ("target", "Goal ▼ 0.75/wk")])
            ChangeCard(reason: "Needs your OK · changes targets", title: "Targets from Wednesday",
                       rows: [("Calories", "2,450", "2,340"), ("Protein (floor)", "180 g", "180 g"), ("Carbs", "240 g", "213 g"), ("Fat", "75 g", "75 g")],
                       note: "Expenditure 2,710 − 375 for ▼ 0.75 lb a week = 2,335, rounded to 2,340. The 110 kcal comes from carbs; protein and fat stay. Past days keep their old targets.",
                       approve: "Use new targets", decline: "Keep current")
        }
    }
}

/// Top-left viewfinder corner; mirrored for the other three.
nonisolated struct Corner: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + 8))
        p.addQuadCurve(to: CGPoint(x: r.minX + 8, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}
