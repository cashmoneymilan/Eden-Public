import SwiftUI

struct CalendarBlock: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var spec: CalendarSpec
    var actions: [BlockAction] = []
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        let data = CalendarData(store: store, spec: spec)
        let calendar = store.clock.calendar
        let months = Dictionary(grouping: data.days) { calendar.dateInterval(of: .month, for: $0.point.date)!.start }
        Panel(padding: 16) {
            Text("\(spec.metric.title) \(spec.comparison.rawValue) \(spec.metric.formatWithUnit(spec.threshold, weightUnit: store.weightUnit))")
                .font(typeScale.bodyMedium).foregroundStyle(look.ink)
            Text(data.summary).font(typeScale.secondary.monospacedDigit()).foregroundStyle(look.mute)
                .padding(.top, 2)
            ForEach(months.keys.sorted(), id: \.self) { month in
                let days = months[month]!
                let first = days.first!.point.date
                let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(typeScale.caption).foregroundStyle(look.mute).padding(.top, 14)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 10) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7])
                            .font(typeScale.caption).foregroundStyle(look.faint)
                    }
                    ForEach(0..<leading, id: \.self) { _ in Color.clear.frame(height: 30) }
                    ForEach(days) { day in
                        ZStack {
                            Circle().fill(day.hit == true ? look.accent : (day.hit == false ? look.track : .clear))
                            if day.hit == nil { Circle().stroke(look.faint.opacity(0.5), lineWidth: 1) }
                            Text("\(calendar.component(.day, from: day.point.date))")
                                .font(typeScale.caption.monospacedDigit())
                                .foregroundStyle(day.hit == true ? look.onAccent : look.mute)
                        }
                        .frame(width: 30, height: 30)
                        .accessibilityLabel("\(day.point.date.formatted(date: .abbreviated, time: .omitted)): \(day.hit.map { $0 ? "Met threshold" : "Did not meet threshold" } ?? "No data")\(day.point.partial ? ", so far today" : "")")
                    }
                }
            }
            Text("Filled: met threshold · Track: missed · Outline: no data")
                .font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 10)
            if data.observed < spec.days {
                Text("\(spec.days - data.observed) days without data")
                    .font(typeScale.caption).foregroundStyle(look.faint).padding(.top, 2)
            }
            BlockActionRow(actions: actions)
        }
    }
}
