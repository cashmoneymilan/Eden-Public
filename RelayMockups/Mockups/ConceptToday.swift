import SwiftUI

// MARK: T1 Morning brief

struct MorningBriefView: View {
    var step: Int
    @Environment(\.look) var look

    var body: some View {
        Page(spacing: 24) {
            PageHeader(title: "Today", subtitle: "Tuesday, October 6").appear()
            BriefPanel().appear(0.03)
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "At a glance", detail: "9:41 AM")
                Panel(padding: 16) {
                    Grid(horizontalSpacing: 14, verticalSpacing: 18) {
                        GridRow {
                            MiniStat(label: "Sleep", value: "7h 24m", target: "7.5h", color: Domain.sleep(look), progress: 0.987)
                            MiniStat(label: "Recovery", value: "64", unit: "%", color: Domain.recovery(64, look), progress: 0.64)
                            MiniStat(label: "Protein", value: "38", target: "180 g", color: Domain.protein(look), progress: 38.0 / 180)
                        }
                        GridRow {
                            MiniStat(label: "Weight", value: "179.1", unit: "lb", note: "7-day avg ▼ 0.6", noteGood: true)
                            MiniStat(label: "Steps", value: "1,240", target: "8k", color: look.mute, progress: 0.155)
                            MiniStat(label: "Lifts", value: "1", target: "4 this wk", color: look.accent, progress: 0.25)
                        }
                    }
                }
            }
            .id("glance").appear(0.06)

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Meals decided", detail: "last night", action: "Change")
                Panel(padding: 16) {
                    Line(symbol: "sun.horizon", symbolColor: look.mute, title: "Lunch · chicken bowl", detail: "Double chicken, no rice · planned") { Value(text: "72", unit: "g P") }
                    Rule(inset: 34)
                    Line(symbol: "moon", symbolColor: look.mute, title: "Dinner · salmon, rice, greens", detail: "Cooked Sunday · planned") { Value(text: "48", unit: "g P") }
                }
            }
            .id("meals")

            CoachNote(text: "Yesterday was 3,050 kcal. Nothing changes today: no cut, no extra cardio. The 7-day average absorbs it.",
                      stamp: "About yesterday")

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Tonight", action: "Adjust")
                Panel(padding: 16) {
                    Line(symbol: "moon", symbolColor: Domain.sleep(look), title: "Wind down", detail: "Phone on the charger") { Value(text: "10:00 PM") }
                    Rule(inset: 34)
                    Line(symbol: "bed.double", symbolColor: Domain.sleep(look), title: "Lights out", detail: "7h 45m before your alarm") { Value(text: "10:45 PM") }
                }
            }
        }
    }
}

struct BriefPanel: View {
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                OrbView(state: .idle, size: 24)
                Text("Morning brief").font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink)
                Spacer()
                Text("Eden · 6:52 AM").font(TypeScale.caption).foregroundStyle(look.faint)
            }
            Text("Short night, good quality. 7h 24m asleep, six minutes under your line, but your most deep sleep in two weeks. Recovery 64%, inside your normal.")
                .font(.system(size: 20, weight: .regular, design: .serif)).foregroundStyle(look.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            Text("What matters today").font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 20)
            VStack(alignment: .leading, spacing: 14) {
                item(1, "Get protein to 180 g", "You stopped at 162 and 171 g the last two days. Lunch and dinner already cover 120 g; add a shake at 4 PM.")
                item(2, "Lift Lower A", "1 of 4 sessions this week. Northside is usually quiet at 5:30 PM.")
            }
            .padding(.top, 10)

            Rule().padding(.vertical, 16)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13, weight: .medium)).foregroundStyle(look.amber).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("One adjustment").font(TypeScale.label).foregroundStyle(look.amber)
                    Text("Lights out at 10:30 tonight instead of 10:45, to get back over 7.5 h.")
                        .font(.system(size: 15)).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Text("Not today").font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(Capsule().strokeBorder(look.isGlass ? Color.black.opacity(0.14) : Color.white.opacity(0.18)))
                Text("Move it").font(.system(size: 14, weight: .medium)).foregroundStyle(look.onPrimary)
                    .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(look.primaryFill))
            }
            .padding(.top, 12)
        }
        .padding(18)
        .relaySurface(radius: 22)
    }

    func item(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.system(size: 22, weight: .regular, design: .serif)).foregroundStyle(look.accentInk).frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                Text(detail).font(TypeScale.secondary).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: T3 Timeline

struct DayTimelineView: View {
    var evening: Bool
    @Environment(\.look) var look

    enum When { case past, future }
    struct Event { var time: String; var symbol: String; var color: Color?; var title: String; var detail: String; var value: String?; var when: When; var height: CGFloat = 0 }

    var events: [Event] {
        let s = Domain.sleep(look)
        var e: [Event] = [
            Event(time: "10:52 PM", symbol: "moon.fill", color: s, title: "Slept 7h 24m", detail: "Deep 1h 28m · best in 2 weeks", value: "6m short", when: .past, height: 46),
            Event(time: "6:41 AM", symbol: "sunrise", color: look.mute, title: "Woke · recovery 64%", detail: "HRV 41 ms · RHR 54 bpm", value: nil, when: .past),
            Event(time: "7:05 AM", symbol: "scalemass", color: look.mute, title: "Weighed 178.4 lb", detail: "7-day average 179.1 · ▼ 0.6", value: nil, when: .past),
            Event(time: "8:10 AM", symbol: "fork.knife", color: Domain.protein(look), title: "Breakfast", detail: "Oikos Pro, berries, latte", value: "38 g P", when: .past),
        ]
        if evening {
            e += [
                Event(time: "12:40 PM", symbol: "fork.knife", color: Domain.protein(look), title: "Lunch · chicken bowl", detail: "As planned", value: "72 g P", when: .past),
                Event(time: "4:05 PM", symbol: "cup.and.saucer", color: Domain.protein(look), title: "Shake", detail: "Core Power Elite", value: "42 g P", when: .past),
                Event(time: "5:34 PM", symbol: "dumbbell.fill", color: look.accentInk, title: "Lower A · 54 min", detail: "16 sets · squat 245 × 5, a best", value: "2 of 4", when: .past),
                Event(time: "7:30 PM", symbol: "fork.knife", color: Domain.protein(look), title: "Dinner · salmon, rice, greens", detail: "Protein floor hit: 200 g", value: "48 g P", when: .past),
                Event(time: "10:00 PM", symbol: "iphone.slash", color: Domain.sleep(look), title: "Wind down", detail: "Phone on the charger", value: nil, when: .future),
                Event(time: "10:30 PM", symbol: "bed.double", color: Domain.sleep(look), title: "Lights out", detail: "8h 11m before your alarm", value: nil, when: .future),
            ]
        } else {
            e += [
                Event(time: "12:30 PM", symbol: "fork.knife", color: Domain.protein(look), title: "Lunch · chicken bowl", detail: "Decided last night", value: "72 g P", when: .future),
                Event(time: "4:00 PM", symbol: "cup.and.saucer", color: Domain.protein(look), title: "Shake", detail: "Closes the protein gap", value: "42 g P", when: .future),
                Event(time: "5:30 PM", symbol: "dumbbell", color: look.mute, title: "Lower A at Northside", detail: "Usually quiet at this hour", value: "~55 min", when: .future),
                Event(time: "7:30 PM", symbol: "fork.knife", color: Domain.protein(look), title: "Dinner · salmon, rice, greens", detail: "Cooked Sunday", value: "48 g P", when: .future),
                Event(time: "10:30 PM", symbol: "bed.double", color: Domain.sleep(look), title: "Lights out", detail: "Moved 15 min earlier", value: nil, when: .future),
            ]
        }
        return e
    }

    var nowIndex: Int { evening ? 8 : 4 }

    var body: some View {
        Page(spacing: 18) {
            PageHeader(title: "Today", subtitle: evening ? "Tuesday, October 6 · evening" : "Tuesday, October 6").appear()
            HStack(spacing: 14) {
                summary("Protein", evening ? "200" : "38", "180 g", Domain.protein(look))
                summary("Calories", evening ? "2,410" : "412", "2,450", Domain.calories(look))
                summary("Steps", evening ? "9,320" : "1,240", "8–10k", look.mute)
            }
            .padding(.horizontal, 4)
            .appear(0.02)
            VStack(spacing: 0) {
                ForEach(events.indices, id: \.self) { i in
                    if i == nowIndex { nowMarker }
                    row(events[i], last: i == events.count - 1)
                }
            }
            .appear(0.05)
        }
    }

    func summary(_ k: String, _ v: String, _ t: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) { Circle().fill(c).frame(width: 6, height: 6); Text(k).font(TypeScale.caption).foregroundStyle(look.mute) }
            (Text(v).font(.system(size: 18, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
             + Text(" / " + t).font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var nowMarker: some View {
        HStack(spacing: 0) {
            Text(evening ? "8:40 PM" : "9:41 AM").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(look.onAccent)
                .padding(.horizontal, 7).frame(height: 22).background(Capsule().fill(look.accent))
                .frame(width: 70, alignment: .leading)
            Circle().fill(look.accent).frame(width: 9, height: 9)
            Rectangle().fill(look.accent).frame(height: 1.5)
        }
        .padding(.vertical, 6)
    }

    func row(_ e: Event, last: Bool) -> some View {
        let past = e.when == .past
        return HStack(alignment: .top, spacing: 0) {
            Text(e.time).font(.system(size: 12).monospacedDigit()).foregroundStyle(past ? look.mute : look.faint)
                .frame(width: 66, alignment: .leading).padding(.top, 3)
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(past ? (e.color ?? look.mute) : look.bg).frame(width: 9, height: 9)
                    if !past { Circle().strokeBorder(look.faint, lineWidth: 1.2).frame(width: 9, height: 9) }
                }
                .padding(.top, 6)
                if !last {
                    Rectangle().fill(past ? look.rule.opacity(3) : look.rule)
                        .frame(width: past ? 1.5 : 1)
                        .frame(maxHeight: .infinity)
                        .overlay {
                            if e.height > 0 {
                                RoundedRectangle(cornerRadius: 3).fill(Domain.sleep(look).opacity(0.75)).frame(width: 5)
                            }
                        }
                }
            }
            .frame(width: 14)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: e.symbol).font(.system(size: 14)).foregroundStyle(past ? (e.color ?? look.mute) : look.faint)
                    .frame(width: 20).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(TypeScale.body).foregroundStyle(past ? look.ink : look.mute)
                    Text(e.detail).font(TypeScale.label).foregroundStyle(look.faint)
                }
                Spacer(minLength: 6)
                if let v = e.value {
                    Text(v).font(.system(size: 13).monospacedDigit()).foregroundStyle(past ? look.mute : look.faint).padding(.top, 2)
                }
            }
            .padding(.leading, 10)
            .padding(.bottom, e.height > 0 ? 34 : 18)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
