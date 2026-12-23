import Foundation
import Testing
@testable import RelayMockups

struct EdenMomentsTests {
    private let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_792_000_000))
    private func at(_ h: Int, _ m: Int = 0) -> Date { day.addingTimeInterval(Double(h * 3600 + m * 60)) }

    private var sample: EdenSnapshot {
        var s = EdenSnapshot.placeholder
        s.workoutActive = false
        s.trainingAt = at(17, 15); s.windDownAt = at(22, 15); s.lightsOutAt = at(22, 45); s.doseAt = nil
        s.supplements = [.init(id: "b12", name: "B12", time: nil, taken: true, at: at(8)),
                         .init(id: "mag", name: "Magnesium", time: nil, taken: false, at: at(21, 30))]
        return s
    }

    @Test func dayRunsThroughEachMoment() {
        let s = sample
        #expect(EdenMoments.moment(s, at: at(2)) == .windDown)
        #expect(EdenMoments.moment(s, at: at(8, 30)) == .daybreak)
        #expect(EdenMoments.moment(s, at: at(14)) == .fuel)
        #expect(EdenMoments.moment(s, at: at(15, 45)) == .train)        // 90 min before 5:15
        #expect(EdenMoments.moment(s, at: at(18, 15)) == .train)        // up to an hour after
        #expect(EdenMoments.moment(s, at: at(18, 16)) == .fuel)
        #expect(EdenMoments.moment(s, at: at(21)) == .supplements)      // 30 min before 9:30
        #expect(EdenMoments.moment(s, at: at(22, 31)) == .windDown)
    }

    @Test func takenSupplementsAndNoDueLiftDontTakeOver() {
        var s = sample
        s.supplements = s.supplements?.map { var x = $0; x.taken = true; return x }
        s.trainingAt = nil
        #expect(EdenMoments.moment(s, at: at(21)) == .fuel)
        #expect(EdenMoments.moment(s, at: at(16, 30)) == .fuel)
    }

    @Test func workoutAndDoseDayComeFirst() {
        var s = sample
        s.doseAt = at(19)
        #expect(EdenMoments.moment(s, at: at(17, 59)) == .train)
        #expect(EdenMoments.moment(s, at: at(18)) == .dose)
        s.workoutActive = true
        #expect(EdenMoments.moment(s, at: at(18)) == .workout)
    }

    @Test func timelineHasAnEntryAtEveryChange() {
        let s = sample
        let times = EdenMoments.changeTimes(s, from: at(9))
        #expect(times.first == at(9))
        #expect(times.contains(at(11)))
        #expect(times.contains(at(15, 45)))
        #expect(times.contains(at(21)))
        #expect(times.contains(at(21, 45)))
        #expect(times == times.sorted() && Set(times).count == times.count)
        #expect(times.allSatisfy { $0 >= at(9) && $0 < at(9).addingTimeInterval(24 * 3600) })
        // Every interval between entries has one answer, so the widget is right between reloads.
        for (a, b) in zip(times, times.dropFirst()) {
            let mid = a.addingTimeInterval(b.timeIntervalSince(a) / 2)
            #expect(EdenMoments.moment(s, at: a.addingTimeInterval(1)) == EdenMoments.moment(s, at: mid) || b.timeIntervalSince(a) < 3)
        }
    }

    @Test func smartStackScoresTheCurrentMomentHighest() {
        let s = sample
        #expect(EdenMoments.relevance(of: .daybreak, in: s, at: at(8)) == 90)
        #expect(EdenMoments.relevance(of: .supplements, in: s, at: at(8)) < 20)
        #expect(EdenMoments.relevance(of: .train, in: s, at: at(16)) == 90)
        #expect(EdenMoments.relevance(of: .supplements, in: s, at: at(21, 10)) == 90)
        #expect(EdenMoments.relevance(of: .daybreak, in: s, at: at(21, 10)) < 20)
    }
}
