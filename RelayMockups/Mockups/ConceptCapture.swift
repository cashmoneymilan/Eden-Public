import SwiftUI

// MARK: C1 Orb hold-to-talk on every tab

struct CaptureOrbConcept: View {
    var step: Int
    @Environment(\.look) var look

    var body: some View {
        ZStack(alignment: .top) {
            AppShell(selected: 1) { FoodView() }
            if step < 3 {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea().opacity(0.9)
                look.bg.opacity(0.78).ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack {
                        Text(step == 1 ? "Holding the orb" : "Eden")
                            .font(TypeScale.label).foregroundStyle(look.mute)
                        Spacer()
                        ZStack {
                            if step == 1 { HoldRings(size: 56) }
                            OrbView(state: step == 1 ? .listening : .speaking, size: step == 1 ? 50 : 40)
                                .frame(width: 60, height: 60)
                                .glassEffect(.regular, in: .circle)
                        }
                        .frame(width: 60, height: 60)
                    }
                    .padding(.horizontal, 18).padding(.top, 2)
                    Group {
                        if step == 1 {
                            ListeningPanel(prompt: "Listening · Food",
                                           settled: "Just had a Core Power, the chocolate one, and an",
                                           live: "apple",
                                           elapsed: "0:04",
                                           hint: "Release to send · slide left to cancel")
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("“Just had a Core Power, the chocolate one, and an apple.”")
                                    .font(.system(size: 17, design: .serif)).foregroundStyle(look.mute)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 4)
                                LogCard(destination: "Log to Snack · 3:12 PM", title: "Core Power and an apple",
                                        items: [LogItem(name: "Core Power Elite, chocolate", amount: "1 bottle · 414 mL", kcal: 230, protein: 42, badge: (.barcode, "Barcode")),
                                                LogItem(name: "Apple, Honeycrisp", amount: "1 medium", kcal: 95, protein: 0)],
                                        trust: "Both logged before · food logs auto-save after 5 approvals",
                                        mode: .countdown(4, 0.8))
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 14)
                    .appear()
                    Spacer()
                }
            } else {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(look.good)
                        Text("Saved to Snack").font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                        Text("325 kcal · 42 g P").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                        Spacer(minLength: 6)
                        Text("Undo").font(.system(size: 14, weight: .medium)).foregroundStyle(look.accentInk)
                    }
                    .padding(.horizontal, 18).frame(height: 50)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, 22).padding(.bottom, 92)
                }
            }
        }
    }
}

// MARK: C2 Universal + button

struct CapturePlusConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        let page = ZStack(alignment: .bottom) {
            MorningBriefView(step: 1)
            LinearGradient(colors: [look.bg.opacity(0), look.bg.opacity(0.9), look.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: 150).ignoresSafeArea().allowsHitTesting(false)
            GlassTabBar(items: standardTabs, selected: 0, trailing: .plus)
        }
        if step == 1 {
            page
        } else {
            page.autoSheet([.fraction(0.72)]) { AddAnythingSheet() }
        }
    }
}

struct AddAnythingSheet: View {
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Log").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                Spacer()
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
                    .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: .circle)
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    tile("mic.fill", "Speak", "Hold to talk", hero: true)
                    tile("camera", "Photo", "Plate, label or receipt")
                }
                GridRow {
                    tile("barcode.viewfinder", "Scan", "Barcode")
                    tile("magnifyingglass", "Search", "Foods, exercises, notes")
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Again").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
                VStack(spacing: 0) {
                    quick("fork.knife", "Usual breakfast", "412 kcal · 38 g protein")
                    Rule(inset: 34)
                    quick("scalemass", "Weigh-in", "Yesterday 178.8 lb")
                    Rule(inset: 34)
                    quick("dumbbell", "Start Lower A", "Next in your rotation")
                }
                .padding(.horizontal, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 22)
    }

    func tile(_ s: String, _ t: String, _ d: String, hero: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: s).font(.system(size: 22, weight: .regular))
                .foregroundStyle(hero ? look.onAccent : look.ink)
                .frame(width: 46, height: 46)
                .background(Circle().fill(hero ? look.accent : look.raise))
            Spacer(minLength: 16)
            Text(t).font(.system(size: 17, weight: .medium)).foregroundStyle(look.ink)
            Text(d).font(TypeScale.caption).foregroundStyle(look.mute).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .relaySurface(radius: 20)
    }

    func quick(_ s: String, _ t: String, _ d: String) -> some View {
        Line(symbol: s, title: t, detail: d) {
            Image(systemName: "plus.circle.fill").font(.system(size: 24)).foregroundStyle(look.accentInk)
        }
    }
}

// MARK: C3 Lock screen, Action Button, Siri

struct CaptureSiriConcept: View {
    var step: Int
    @Environment(\.look) var look
    var body: some View {
        switch step {
        case 1:
            ZStack {
                LockScreen(dim: true) {
                    Spacer().frame(height: 0)
                }
                SiriGlow()
                VStack {
                    Spacer()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "button.vertical.left.press").font(.system(size: 13, weight: .medium))
                            Text("Action Button · held").font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.6))
                        (Text("Log in Life ").foregroundStyle(.white)
                         + Text("two eggs and a slice of sourdough ").foregroundStyle(.white)
                         + Text("with butter").foregroundStyle(.white.opacity(0.45)))
                            .font(.system(size: 30, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        VoiceWave(color: .white, bars: 40, height: 34, barWidth: 3).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 30).padding(.bottom, 130)
                }
            }
        case 2:
            ZStack {
                LockScreen(dim: true) { EmptyView() }
                SiriGlow().opacity(0.55)
                VStack {
                    Spacer()
                    Platter {
                        HStack(spacing: 8) {
                            LifeIcon(size: 22)
                            Text("Life").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                            Spacer()
                            Text("Breakfast").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                        }
                        Text("Two eggs, sourdough, butter").font(.system(size: 22, design: .serif)).foregroundStyle(.white).padding(.top, 12)
                        HStack(spacing: 18) {
                            stat("Calories", "330", "kcal")
                            stat("Protein", "17", "g")
                            stat("Today", "55", "/ 180 g P")
                        }
                        .padding(.top, 10)
                        HStack(spacing: 6) {
                            Image(systemName: "sparkle").font(.system(size: 10, weight: .semibold))
                            Text("Estimate · butter assumed 1 tsp").font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(Color(hex: 0xE89A4D)).padding(.top, 12)
                        HStack(spacing: 10) {
                            CountdownRing(remaining: 0.6, label: "3", size: 30).environment(\.look, look)
                            Text("Saving in 3…").font(.system(size: 15)).foregroundStyle(.white)
                            Spacer()
                            Text("Change").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                                .padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(Color.white.opacity(0.14)))
                            Text("Undo").font(.system(size: 15, weight: .medium)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(Color.white))
                        }
                        .padding(.top, 16)
                    }
                    Text("“Logged. That puts you at 55 grams of protein.”")
                        .font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        .padding(.top, 14).padding(.horizontal, 10)
                    Spacer().frame(height: 120)
                }
                .padding(.horizontal, 12)
            }
        default:
            LockScreen {
                VStack(spacing: 10) {
                    Spacer().frame(height: 250)
                    NotificationPlatter(title: "Breakfast saved", bodyText: "Two eggs, sourdough, butter · 330 kcal · 17 g protein. Tap to change.", when: "2m ago")
                    LiveDayActivity()
                }
            }
        }
    }

    func stat(_ k: String, _ v: String, _ u: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(k).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v).font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                Text(u).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

/// The day as a Live Activity: protein, calories, next thing, and a hold-to-talk mic.
struct LiveDayActivity: View {
    @Environment(\.look) var look
    var body: some View {
        Platter {
            HStack(spacing: 8) {
                LifeIcon(size: 22)
                Text("Today").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("Next · lunch 12:30").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
            }
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    row("Protein", "55", "180 g", Domain.protein(look), 55 / 180)
                    row("Calories", "742", "2,450", Domain.calories(look), 742 / 2450)
                }
                Image(systemName: "mic.fill").font(.system(size: 20)).foregroundStyle(.white)
                    .frame(width: 52, height: 52).background(Circle().fill(Color.white.opacity(0.16)))
            }
            .padding(.top, 12)
        }
    }
    func row(_ k: String, _ v: String, _ t: String, _ c: Color, _ p: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(k).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                (Text(v).font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                 + Text(" / " + t).font(.system(size: 12).monospacedDigit()).foregroundStyle(.white.opacity(0.5)))
            }
            Ticks(value: p, target: 1, color: c, count: 34, height: 7)
        }
    }
}
