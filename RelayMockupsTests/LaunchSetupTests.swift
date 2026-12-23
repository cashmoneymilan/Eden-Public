import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct LaunchSetupTests {
    @Test func suggestedTargetsFollowMifflinStJeor() {
        // 30-year-old man, 175 cm, 180 lb (81.6 kg): resting 1765, × 1.375 = 2427 maintenance.
        var s = TargetSuggestion(sex: .male, age: 30, heightCm: 175, weightLb: 180, activity: .light, aim: .maintain)
        #expect(abs(s.maintenance - 2427) < 2)
        #expect(s.targets.kcal == 2450)
        #expect(s.targets.protein == 145)
        #expect(s.targets.proteinFloor == 110)
        s.aim = .lose
        #expect(s.targets.kcal == 1950)
        // Macros add back up to the calories, within rounding.
        let t = s.targets
        #expect(abs(t.protein * 4 + t.carbs * 4 + t.fat * 9 - t.kcal) < 40)
    }

    @Test func suggestedCaloriesNeverGoBelowAFloor() {
        let s = TargetSuggestion(sex: .female, age: 70, heightCm: 150, weightLb: 100, activity: .low, aim: .lose)
        #expect(s.targets.kcal == 1200)
    }

    @Test func supplementProductIDsAndUnits() {
        #expect(SupplementProduct.slug("Vitamin D3 (2000 IU)") == "vitamin-d3-2000-iu")
        #expect(SupplementProduct.slug("  Créatine  ") == "creatine")
        #expect(SupplementProduct.slug("!!") == nil)
        #expect(SupplementProduct.unit("2 capsules") == "capsule")
        #expect(SupplementProduct.unit("1 scoop") == "scoop")
        #expect(SupplementProduct.unit("3 gummies") == "gummy")
        #expect(SupplementProduct.unit("a bit") == "serving")
        #expect(SupplementProduct.payload(id: "creatine", name: "Creatine ", dose: "5 g")
                == .object(["product_id": .string("creatine"), "name": .string("Creatine"), "unit": .string("g")]))
    }

    @Test func whoopConnectionReadsServerStatus() {
        let json = JSONValue.object(["configured": .bool(true), "connected": .bool(true), "bridge": .bool(false),
                                     "needsReconnect": .bool(true), "lastSyncAt": .number(1_800_000_000)])
        let w = WhoopConnection(json)
        #expect(w.configured && w.connected && w.needsReconnect && !w.bridge)
        #expect(w.lastSync == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(WhoopConnection(.object([:])).connected == false)
    }
}
