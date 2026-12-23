import SwiftUI

#if DEBUG
/// Review only (`--widget-gallery`): every widget at its real iPhone size, from the live snapshot (or the sample).
struct WidgetGallery: View {
    @Environment(AppStore.self) private var store
    static var isOn: Bool { LaunchArgs.has("--widget-gallery") }

    var body: some View {
        let s = LaunchArgs.has("--widget-sample") ? EdenSnapshot.placeholder : WidgetBridge.snapshot(store)
        if LaunchArgs.has("--widget-now") { NowGallery() } else {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 18) {
                    frame(158, 158) { RecoveryView(snapshot: s) }
                    frame(158, 158) { TodayRingsView(snapshot: s) }
                }
                frame(338, 158) { QuickLogView(snapshot: s) }
                frame(338, 354) { DayView(snapshot: s) }
                HStack(spacing: 12) {
                    lock(72, 72) { LockView(snapshot: s, familyOverride: .accessoryCircular) }
                    lock(170, 72) { LockView(snapshot: s, familyOverride: .accessoryRectangular) }
                }
                lock(300, 22) { LockView(snapshot: s, familyOverride: .accessoryInline) }
                HStack(spacing: 18) {
                    frame(158, 158) { SupplementsWidgetView(snapshot: s) }
                    frame(158, 158) { RhythmWidgetView(snapshot: s) }
                }
                frame(338, 158) { SupplementsWidgetView(snapshot: s, medium: true) }
                frame(338, 158) { RhythmWidgetView(snapshot: s, medium: true) }
                HStack(spacing: 18) {
                    frame(158, 158) { MetricWidgetView(snapshot: s, metric: .protein) }
                    frame(158, 158) { NextDoseWidgetView(snapshot: s) }
                }
                frame(338, 158) { WeightWidgetView(snapshot: s) }
                frame(338, 158) { DaybreakWidgetView(snapshot: s) }
                frame(338, 158) { RecoveryMediumView(snapshot: s) }
                frame(158, 158) { RecoveryView(snapshot: nil) }
                LockActivityView(attributes: .init(routine: "Upper A"),
                                 state: .init(restEndsAt: .now.addingTimeInterval(84), restDuration: 120, exercise: "Incline Bench Press (Dumbbell)",
                                              setLabel: "Set 1 of 3", nextLine: "65 lb × 9 · last time 65 × 9", startedAt: .now.addingTimeInterval(-111)))
                    .frame(width: 370).background(Color(red: 0.07, green: 0.07, blue: 0.08).opacity(0.92), in: .rect(cornerRadius: 24))
            }
            .padding(20)
        }
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.29, blue: 0.24), Color(red: 0.05, green: 0.06, blue: 0.07)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        }
    }

    func frame<V: View>(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().padding(14).frame(width: w, height: h).background(EW.panel, in: .rect(cornerRadius: 22))
    }
    func lock<V: View>(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().foregroundStyle(.white).frame(width: w, height: h).background(.white.opacity(0.14), in: .rect(cornerRadius: h > 30 ? 16 : 6))
    }
}

/// `--widget-gallery --widget-now`: the Now widget at each moment of a sample day, small and medium.
struct NowGallery: View {
    var body: some View {
        let day = Calendar.current.startOfDay(for: .now)
        func at(_ h: Int, _ m: Int = 0) -> Date { day.addingTimeInterval(Double(h * 3600 + m * 60)) }
        var s = EdenSnapshot.placeholder
        s.trainingAt = at(17, 15); s.windDownAt = at(22, 15); s.lightsOutAt = at(22, 45)
        s.supplements = [.init(id: "b12", name: "B12", time: "8 AM", taken: true, at: at(8)),
                         .init(id: "creatine", name: "Creatine", time: "8 AM", taken: true, at: at(8)),
                         .init(id: "mag", name: "Magnesium", time: "9:30 PM", taken: false, at: at(21, 30)),
                         .init(id: "zinc", name: "Zinc", time: "9:30 PM", taken: false, at: at(21, 30))]
        var dose = s; dose.doseAt = at(19)
        var lifting = s; lifting.workoutActive = true
        let rows: [(String, EdenSnapshot, Date)] = [("8:30 AM", s, at(8, 30)), ("2 PM", s, at(14)), ("4:30 PM", s, at(16, 30)),
                                                    ("6:30 PM · dose day", dose, at(18, 30)), ("9:15 PM", s, at(21, 15)),
                                                    ("10:40 PM", s, at(22, 40)), ("Lifting", lifting, at(17, 30))]
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(rows, id: \.0) { label, snap, time in
                    Text("\(label) · \(EdenMoments.moment(snap, at: time).title)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    tile(338) { NowWidgetView(snapshot: snap, at: time, medium: true) }
                }
                LazyVGrid(columns: [GridItem(.fixed(158), spacing: 18), GridItem(.fixed(158))], alignment: .leading, spacing: 18) {
                    ForEach(rows, id: \.0) { label, snap, time in tile(158) { NowWidgetView(snapshot: snap, at: time) } }
                }
            }
            .padding(16)
        }
        .background(Color(red: 0.12, green: 0.2, blue: 0.17).ignoresSafeArea())
    }
    func tile<V: View>(_ w: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().padding(14).frame(width: w, height: 158).background(EW.panel, in: .rect(cornerRadius: 22))
    }
}
#endif
