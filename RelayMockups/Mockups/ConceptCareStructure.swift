import SwiftUI

// MARK: E2 Evening voice check-in

struct CareVoiceConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            AppShell(selected: 4) { CareView() }
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea().opacity(0.95)
            look.bg.opacity(0.82).ignoresSafeArea()
            if step == 1 { listening } else { result }
        }
    }

    var listening: some View {
        VStack(spacing: 0) {
            Text("Evening check-in · 9:32 PM").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 30)
            Text("How was today?").font(.system(size: 34, design: .serif)).foregroundStyle(look.ink).padding(.top, 8)
            ZStack {
                HoldRings(size: 120)
                Circle().trim(from: 0, to: 0.6).stroke(Look.listeningInk, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 150, height: 150)
                Circle().stroke(look.track, lineWidth: 3).frame(width: 150, height: 150)
                OrbView(state: .listening, size: 120)
            }
            .frame(height: 220).padding(.top, 16)
            Text("0:18 of 0:30").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.faint)
            LiveWords(settled: "Pretty good day. Energy dipped after lunch, quads are wrecked from Lower A. Mood's good. Took the magnesium with dinner, and",
                      live: "I'm a bit",
                      size: 24, align: .center)
                .padding(.horizontal, 26).padding(.top, 24)
            VoiceWave(color: Look.listeningInk, bars: 40, height: 40, barWidth: 3).padding(.top, 22)
            Spacer()
            Text("Tap the orb when you're done").font(TypeScale.caption).foregroundStyle(look.faint).padding(.bottom, 40)
        }
        .padding(.horizontal, 18)
        .appear()
    }

    var result: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    OrbView(state: .idle, size: 26)
                    Text("Tonight's check-in").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                    Spacer()
                    Text("from 28 s of voice").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                .padding(.top, 20)
                VStack(alignment: .leading, spacing: 0) {
                    score("Mood", 4, "“mood's good”")
                    Rule()
                    score("Energy", 2, "“energy dipped after lunch”")
                    Rule()
                    score("Soreness", 4, "“quads are wrecked” · quads")
                    Rule()
                    HStack {
                        Text("Stress").font(TypeScale.body).foregroundStyle(look.mute)
                        Spacer()
                        Text("Not mentioned · left blank").font(TypeScale.label).foregroundStyle(look.faint)
                    }
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, 16).padding(.vertical, 4).relaySurface(radius: 18)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Journal").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
                    Text("Pretty good day. Energy dipped after lunch; quads are wrecked from Lower A. Mood's good. A bit wired, so phone away early tonight.")
                        .font(.system(size: 18, design: .serif)).foregroundStyle(look.ink).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).relaySurface(radius: 18)
                    Text("Your words, punctuation only.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                }

                VStack(spacing: 0) {
                    CheckLine(done: true, title: "Magnesium glycinate", detail: "“took the magnesium with dinner”")
                    Rule(inset: 34)
                    CheckLine(done: true, title: "Creatine 5 g", detail: "Already ticked at 8:02 AM")
                }
                .padding(.horizontal, 16).relaySurface(radius: 18)

                HStack(spacing: 12) {
                    CountdownRing(remaining: 0.8, label: "4", size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Saving in 4…").font(.system(size: 15)).foregroundStyle(look.ink)
                        Text("Check-ins auto-save · approved 12 times").font(TypeScale.caption).foregroundStyle(look.mute)
                    }
                    Spacer()
                    Text("Edit").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Capsule().strokeBorder(Color.white.opacity(0.18)))
                }
                .padding(16).relaySurface(radius: 18)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(look.accent.opacity(0.45)))
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .appear()
    }

    func score(_ k: String, _ v: Int, _ q: String) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(k).font(TypeScale.body).foregroundStyle(look.ink)
                Text(q).font(TypeScale.caption).foregroundStyle(look.mute)
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { i in
                    Capsule().fill(i <= v ? look.accent : look.track).frame(width: 14, height: 8)
                }
            }
            Text("\(v)").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(look.ink).frame(width: 18, alignment: .trailing)
        }
        .padding(.vertical, 12)
    }
}

// MARK: S2 Two modes: Do / Understand

struct StructureModesConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        ZStack(alignment: .bottom) {
            Page(spacing: 22) {
                PageHeader(title: step == 1 ? "Do" : "Understand",
                           subtitle: step == 1 ? "Tuesday, October 6 · 9:41 AM" : "How you're doing, and why",
                           showOrb: false).appear()
                if step == 1 { doMode } else { understand }
                Spacer().frame(height: 80)
            }
            LinearGradient(colors: [look.bg.opacity(0), look.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: 130).ignoresSafeArea().allowsHitTesting(false)
            GlassTabBar(items: [("Do", "checkmark.circle"), ("Understand", "chart.xyaxis.line")], selected: step == 1 ? 0 : 1, trailing: .orb)
                .padding(.horizontal, 30)
        }
    }

    var doMode: some View {
        VStack(alignment: .leading, spacing: 22) {
            CoachNote(text: "Short night, good quality. Two things today: protein to 180 g, and Lower A.", stamp: "Eden · 6:52 AM")
            HStack(spacing: 10) {
                quick("mic.fill", "Speak", hero: true); quick("camera", "Photo"); quick("barcode.viewfinder", "Scan"); quick("magnifyingglass", "Search")
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Next")
                VStack(spacing: 0) {
                    row("fork.knife", Domain.protein(look), "Lunch · chicken bowl", "12:30 PM · planned", "72 g P")
                    Rule(inset: 34)
                    row("cup.and.saucer", Domain.protein(look), "Shake", "4:00 PM · closes the gap", "42 g P")
                    Rule(inset: 34)
                    HStack {
                        Line(symbol: "dumbbell", symbolColor: look.accentInk, title: "Lower A", detail: "5:30 PM · Northside")
                        Text("Start").font(.system(size: 14, weight: .medium)).foregroundStyle(look.onAccent)
                            .padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(look.accent))
                    }
                    Rule(inset: 34)
                    row("waveform", look.mute, "Evening check-in", "9:30 PM · 30 seconds", nil)
                }
                .padding(.horizontal, 16).relaySurface(radius: 18)
            }
            Panel(padding: 16) {
                HStack(spacing: 12) {
                    MiniStat(label: "Protein", value: "38", target: "180 g", color: Domain.protein(look), progress: 38.0 / 180)
                    MiniStat(label: "Calories", value: "412", target: "2,450", color: Domain.calories(look), progress: 412.0 / 2450)
                    MiniStat(label: "Steps", value: "1,240", target: "8k", color: look.mute, progress: 0.155)
                }
            }
        }
    }

    var understand: some View {
        VStack(alignment: .leading, spacing: 22) {
            Panel {
                Text("This week").font(TypeScale.label).foregroundStyle(look.mute)
                Text("A solid week. Four lifts, protein on five of six days, trend still moving down. Sleep slipped.")
                    .font(.system(size: 19, design: .serif)).foregroundStyle(look.ink).padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Read the week").font(.system(size: 15)).foregroundStyle(look.accentInk).padding(.top, 10)
            }
            group("Body", [("scalemass", "Weight", "179.1 lb · 7-day ▼ 0.6"), ("ruler", "Measurements", "Waist 33.5 in · Sept 28")])
            group("Sleep and recovery", [("moon", "Sleep", "7h 03m average"), ("heart", "Recovery, HRV, RHR", "64% today")])
            group("Food", [("checklist", "Weekly check-in", "Proposal waiting"), ("calendar", "Diary history", "6 of 7 complete")])
            group("Training", [("dumbbell", "History", "13 sessions in 30 days"), ("trophy", "Bests", "Squat 245 × 5")])
            group("Care", [("list.bullet.rectangle", "Plan", "8 commandments"), ("pills", "Supplements", "93% this month"), ("cross.vial", "Labs", "Sept 2 · 2 flagged")])
        }
    }

    func quick(_ s: String, _ t: String, hero: Bool = false) -> some View {
        VStack(spacing: 8) {
            Image(systemName: s).font(.system(size: 19)).foregroundStyle(hero ? look.onAccent : look.ink)
                .frame(width: 52, height: 52).background(Circle().fill(hero ? look.accent : look.raise))
            Text(t).font(TypeScale.caption).foregroundStyle(look.mute)
        }
        .frame(maxWidth: .infinity)
    }
    func row(_ s: String, _ c: Color, _ t: String, _ d: String, _ v: String?) -> some View {
        Line(symbol: s, symbolColor: c, title: t, detail: d) { if let v { Value(text: v) } }
    }
    func group(_ title: String, _ rows: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: title)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    Line(symbol: rows[i].0, title: rows[i].1, detail: rows[i].2, chevron: true)
                    if i < rows.count - 1 { Rule(inset: 34) }
                }
            }
            .padding(.horizontal, 16).relaySurface(radius: 18)
        }
    }
}

// MARK: S3 Two apps

struct GymIcon: View {
    var size: CGFloat = 60
    @Environment(\.look) var look
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(LinearGradient(colors: [look.accent, look.palette(.working).2], startPoint: .top, endPoint: .bottom))
            .overlay(Image(systemName: "dumbbell.fill").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(look.onAccent))
            .frame(width: size, height: size)
    }
}

struct StructureTwoAppsConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        switch step {
        case 1: homeScreen
        case 2: gymApp
        default:
            AppShell(tabs: [("Today", "sun.max"), ("Food", "fork.knife"), ("Trends", "chart.xyaxis.line"), ("Care", "heart.text.square")], selected: 0) {
                Page(spacing: 22) {
                    PageHeader(title: "Today", subtitle: "Tuesday, October 6").appear()
                    BriefPanel()
                    Panel(padding: 16) {
                        HStack(spacing: 12) {
                            GymIcon(size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lower A at 5:30").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                                Text("Training lives in the Gym app").font(TypeScale.label).foregroundStyle(look.mute)
                            }
                            Spacer()
                            Text("Open Gym").font(.system(size: 14, weight: .medium)).foregroundStyle(look.onPrimary)
                                .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(look.primaryFill))
                        }
                    }
                }
            }
        }
    }

    var homeScreen: some View {
        ZStack {
            Wallpaper()
            VStack(spacing: 0) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 4), spacing: 26) {
                    ForEach(0..<20, id: \.self) { i in
                        VStack(spacing: 7) {
                            if i == 0 { LifeIcon(size: 64) }
                            else if i == 1 { GymIcon(size: 64) }
                            else { RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill(Color.white.opacity(0.08)).frame(width: 64, height: 64) }
                            Text(i == 0 ? "Life" : (i == 1 ? "Gym" : " ")).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                        }
                    }
                }
                .padding(.horizontal, 26).padding(.top, 70)
                Spacer()
                Text("Search").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 16).frame(height: 32).glassEffect(.regular, in: .capsule)
                HStack(spacing: 26) {
                    ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill(Color.white.opacity(0.1)).frame(width: 64, height: 64) }
                }
                .padding(18).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
                .padding(.top, 18).padding(.bottom, 12)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    var gymApp: some View {
        ZStack(alignment: .bottom) {
            Page(spacing: 22) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Gym").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                        Text("Northside · open until 11 PM").font(TypeScale.subtitle).foregroundStyle(look.mute)
                    }
                    Spacer()
                    GymIcon(size: 40)
                }
                .padding(.top, 6).appear()
                Panel {
                    Text("Next").font(TypeScale.label).foregroundStyle(look.mute)
                    Text("Lower A").font(.system(size: 34, design: .serif)).foregroundStyle(look.ink).padding(.top, 2)
                    Text("5 exercises · 16 sets · about 55 min").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 2)
                    HStack(spacing: 6) {
                        Image(systemName: "heart").font(.system(size: 11))
                        Text("Recovery 64% from Life · full session").font(TypeScale.caption)
                    }
                    .foregroundStyle(look.faint).padding(.top, 10)
                    Button("Start Lower A") {}.buttonStyle(RelayButton(kind: .accent, full: true)).padding(.top, 16)
                }
                .appear(0.02)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(Sample.routines.indices, id: \.self) { i in RoutineTile(routine: Sample.routines[i], next: Sample.routines[i].name == "Lower A") }
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "This week", detail: "1 of 4")
                    RoutineBars(marks: Sample.marks("x......"), height: 18)
                }
            }
            GlassTabBar(items: [("Workout", "figure.strengthtraining.traditional"), ("History", "calendar"), ("Exercises", "list.bullet")], selected: 0)
                .padding(.horizontal, 30)
        }
    }
}

// MARK: Settings

struct SettingsConceptView: View {
    @Environment(\.look) var look
    @State private var countdown = 5.0
    @State private var appearance = 1
    var body: some View {
        NavigationStack {
            Page(spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                    Text("Look and Eden behaviour").font(TypeScale.subtitle).foregroundStyle(look.mute)
                }
                .appear()

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Appearance")
                    Picker("", selection: $appearance) {
                        Text("Light").tag(0); Text("Dark").tag(1); Text("System").tag(2)
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Accent", detail: "Green")
                    Panel(padding: 14) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 16) {
                            ForEach(Accent.allCases, id: \.self) { a in
                                let l = Look(material: look.material, accentKind: a)
                                VStack(spacing: 6) {
                                    ZStack {
                                        if a == look.accentKind {
                                            Circle().strokeBorder(look.ink, lineWidth: 1.5).frame(width: 58, height: 58)
                                        }
                                        OrbView(state: .idle, size: 42).environment(\.look, l)
                                    }
                                    .frame(width: 60, height: 60)
                                    Text(a.title).font(TypeScale.caption).foregroundStyle(a == look.accentKind ? look.ink : look.mute)
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                }
                            }
                        }
                    }
                    Text("Colour only changes the orb, links, checks and ticks. Data colours (macros, sleep, recovery) never change.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Eden")
                    Panel(padding: 16) {
                        HStack {
                            Text("Auto-save countdown").font(TypeScale.body).foregroundStyle(look.ink)
                            Spacer()
                            Text("\(Int(countdown)) s").font(.system(size: 16, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                        }
                        Slider(value: $countdown, in: 2...10, step: 1) {
                            Text("Countdown")
                        } minimumValueLabel: { Text("2").font(TypeScale.caption).foregroundStyle(look.faint) }
                          maximumValueLabel: { Text("10").font(TypeScale.caption).foregroundStyle(look.faint) }
                            .padding(.top, 6)
                        HStack(spacing: 10) {
                            CountdownRing(remaining: 1, label: "\(Int(countdown))", size: 30)
                            Text("Saving in \(Int(countdown))…").font(.system(size: 14)).foregroundStyle(look.mute)
                            Spacer()
                            Text("Preview").font(TypeScale.caption).foregroundStyle(look.faint)
                        }
                        .padding(.top, 10)
                        Rule().padding(.vertical, 14)
                        Toggle(isOn: .constant(true)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Trust ladder").font(TypeScale.body).foregroundStyle(look.ink)
                                Text("A kind of log auto-saves after you've approved it 5 times").font(TypeScale.label).foregroundStyle(look.mute)
                            }
                        }
                        .tint(look.accent)
                        Rule().padding(.vertical, 14)
                        HStack {
                            Text("Approvals before auto-save").font(TypeScale.body).foregroundStyle(look.ink)
                            Spacer()
                            Stepper("5", value: .constant(5)).labelsHidden()
                            Text("5").font(.system(size: 16, weight: .medium).monospacedDigit()).foregroundStyle(look.ink).frame(width: 20)
                        }
                    }
                    Panel(padding: 16) {
                        Text("Always asks first").font(TypeScale.label).foregroundStyle(look.mute)
                        VStack(alignment: .leading, spacing: 0) {
                            ask("Target and plan changes")
                            ask("Anything new or unusual")
                            ask("Photo estimates")
                            ask("Deleting anything")
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
    func ask(_ t: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "lock").font(.system(size: 12)).foregroundStyle(look.amber).frame(width: 20)
            Text(t).font(TypeScale.secondary).foregroundStyle(look.ink)
            Spacer()
        }
        .padding(.vertical, 7)
    }
}
