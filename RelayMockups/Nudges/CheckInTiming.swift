import Foundation

struct CheckInTiming: Codable, Hashable {
    var middayEnabled = true
    var eveningEnabled = true
    var midday = 750
    var evening = 1230
    var quietStart = 1320
    var quietEnd = 420

    func enabled(_ slot: CheckInSlot) -> Bool { slot == .midday ? middayEnabled : eveningEnabled }
    func time(_ slot: CheckInSlot, on date: Date, calendar: Calendar = .current, delay: Int = 0) -> Date {
        let minute = slot == .midday ? midday : evening
        let proposed = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date)!
        return shifted(calendar.date(byAdding: .minute, value: delay, to: proposed)!, calendar: calendar)
    }
    func isQuiet(_ minute: Int) -> Bool {
        if quietStart == quietEnd { return false }
        return quietStart < quietEnd ? (quietStart..<quietEnd).contains(minute) : minute >= quietStart || minute < quietEnd
    }
    func shifted(_ date: Date, keepingUsualTime: Bool = false, calendar: Calendar = .current) -> Date {
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        guard !keepingUsualTime, isQuiet(minute) else { return date }
        let endDay = quietStart > quietEnd && minute >= quietStart
            ? calendar.date(byAdding: .day, value: 1, to: date)! : date
        return calendar.date(bySettingHour: quietEnd / 60, minute: quietEnd % 60, second: 0, of: endDay)!
    }
}
