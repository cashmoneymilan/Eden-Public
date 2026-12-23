import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct PeptideLogTests {
    private var plan: PeptidePlan {
        .init(id: "B12", product: "Vitamin B12 shot", doseMg: 1000, weekdays: [2], timing: "morning", unit: "mcg")
    }
    private var vial: PeptideVial {
        .init(id: "existing-vial", product: plan.product, strengthMg: 10, waterML: 2, mixedOn: "2026-10-01")
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "PeptideLogTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test func migrationFindsVialsAndRunsOnlyOnce() {
        withDefaults { defaults in
            let care = CareModel()
            care.vials = [vial]
            let settings = SettingsModel(defaults: defaults)
            #expect(!settings.doseCalculator)
            settings.migrateDoseCalculator(care: care)
            #expect(settings.doseCalculator)
            #expect(defaults.bool(forKey: "doseCalculator.migrated"))
            settings.doseCalculator = false
            SettingsModel(defaults: defaults).migrateDoseCalculator(care: care)
            #expect(!defaults.bool(forKey: "doseCalculator"))
        }
    }

    @Test func migrationLeavesEmptyStoreOffEvenIfDataArrivesLater() {
        withDefaults { defaults in
            let care = CareModel()
            let settings = SettingsModel(defaults: defaults)
            settings.migrateDoseCalculator(care: care)
            #expect(!settings.doseCalculator)
            care.vials = [vial]
            settings.migrateDoseCalculator(care: care)
            #expect(!settings.doseCalculator)
        }
    }

    @Test func migrationFindsHistoricalDrawWithoutAVial() {
        withDefaults { defaults in
            let care = CareModel()
            care.peptideDoses = [.init(product: plan.product, amountMg: 1, drawML: 0.2, day: "2026-10-01", time: .now)]
            let settings = SettingsModel(defaults: defaults)
            settings.migrateDoseCalculator(care: care)
            #expect(settings.doseCalculator)
            #expect(SettingsModel(defaults: defaults).doseCalculator)
        }
    }

    @Test func publicLogUsesReportedUnitAndManualInventoryWithUndo() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        store.settings.doseCalculator = false
        store.care.peptides = [plan]
        store.care.vials = [vial] // A retained vial must not enable calculations.
        let actions = ActionRegistry(store: store)
        _ = try actions.perform(.peptidePlan(.init(action: .change, product: plan.product, dosesLeft: 4)))
        let logged = try actions.perform(.logPeptide(product: plan.product, amountMg: 500, site: "Left arm", notes: "Reported by me"))
        let dose = try #require(store.care.peptideDoses.last)
        #expect(dose.amountMg == 500 && dose.unit == "mcg" && dose.notes == "Reported by me")
        #expect(dose.drawML == nil && dose.vialID == nil)
        #expect(dose.payload.object["draw_ml"] == nil)
        #expect(store.care.peptides[0].remainingDoses(in: store.care.peptideDoses) == 3)
        #expect(logged.canUndo())
        logged.undo()
        #expect(store.care.peptides[0].remainingDoses(in: store.care.peptideDoses) == 4)
        _ = try actions.perform(.logPeptide(product: plan.product, amountMg: 1, site: "Right arm", unit: "mL"))
        _ = try actions.perform(.peptidePlan(.init(action: .change, product: plan.product, dosesLeft: 7)))
        _ = try actions.perform(.logPeptide(product: plan.product, amountMg: 25, site: "Left thigh", unit: "IU"))
        #expect(store.care.peptides[0].remainingDoses(in: store.care.peptideDoses) == 6)
        let restored = try JSONDecoder().decode(PeptidePlan.self, from: JSONEncoder().encode(store.care.peptides[0]))
        #expect(restored.remainingDoses(in: store.care.peptideDoses) == 6)
        let removed = try actions.perform(.removePeptideDose(store.care.peptideDoses.last!.id))
        #expect(store.care.peptides[0].remainingDoses(in: store.care.peptideDoses) == 7)
        removed.undo()
        #expect(store.care.peptides[0].remainingDoses(in: store.care.peptideDoses) == 6)
        #expect(throws: ActionRegistry.Failure.self) {
            try actions.perform(.mixVial(product: plan.product, strengthMg: 10, waterML: 2, dosesBefore: 0))
        }
    }

    @Test func publicCoachOmitsAllCalculatorFieldsAndDrawProposal() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        store.settings.doseCalculator = false
        store.care.peptides = [plan]; store.care.vials = [vial]
        _ = try ActionRegistry(store: store).perform(.peptidePlan(.init(action: .change, product: plan.product, dosesLeft: 3)))
        let runner = ToolRunner(store: store)
        let state = try JSONDecoder().decode(JSONValue.self, from: Data(runner.run(name: "get_care", arguments: "{}").output.utf8))
        let row = try #require(state["peptides"].array.first)
        func checkKeys(_ value: JSONValue) {
            switch value {
            case .object(let object):
                for (key, child) in object {
                    #expect(!["draw_ml", "draw_ml_per_dose", "water_ml", "strength_mg", "syringe_units_per_dose"].contains(key))
                    checkKeys(child)
                }
            case .array(let values): values.forEach(checkKeys)
            default: break
            }
        }
        checkKeys(row)
        #expect(row["unit"] == .string("mcg") && row["doses_left"] == .number(3))
        let outcome = runner.run(name: "propose_peptide_dose", arguments: #"{"product":"Vitamin B12 shot","amount":500,"unit":"mcg","site":"Left arm","user_statement":"I took 500 mcg"}"#)
        let proposal = try #require(outcome.blocks.first?.proposal)
        #expect(outcome.ok && proposal.lines.map(\.amount) == ["500 mcg", "Left arm"])
        _ = try ActionRegistry(store: store).perform(proposal.payload)
        #expect(store.care.peptideDoses.last?.drawML == nil)
        #expect(store.care.peptideDoses.last?.unit == "mcg")
    }

    @Test func publicRemindersUseReportedUnitAndHandEnteredCount() throws {
        let store = AppStore(usesLiveData: false, persists: false)
        store.settings.doseCalculator = false
        store.settings.careReminders = true
        var inventory = plan
        inventory.dosesLeft = 8
        store.care.peptides = [inventory]; store.care.vials = [vial]
        store.care.peptideDoses = []
        let now = try #require(LiveMapper.date("2026-10-13 08:00"))
        let reminder = try #require(CareReminders.plan(CareReminderSnapshot(store: store), now: now).first { $0.id.hasPrefix("care.peptide.") })
        #expect(reminder.body.contains("1000 mcg") && reminder.body.contains("8 doses left"))
    }

    @Test func oldCodableRecordsDefaultToMilligrams() throws {
        let oldPlan = Data(#"{"id":"reta","product":"Retatrutide","doseMg":2,"weekdays":[7],"timing":"evening"}"#.utf8)
        let oldDose = Data(#"{"id":"2AAEAD22-63D3-4B7D-A28C-21BF9D00DA95","product":"Retatrutide","amountMg":2,"day":"2026-10-01","time":0}"#.utf8)
        #expect(try JSONDecoder().decode(PeptidePlan.self, from: oldPlan).unit == "mg")
        #expect(try JSONDecoder().decode(PeptideDose.self, from: oldDose).unit == "mg")
    }

    @Test func liveMappingPreservesReportedUnitsAndPlanInventory() throws {
        var inventory = plan
        inventory.dosesLeft = 5; inventory.doseIDsAtRefill = ["old-dose"]; inventory.notes = "My pen"
        let mapped = try #require(LiveMapper.peptidePlan(inventory.payload))
        #expect(mapped.unit == "mcg" && mapped.dosesLeft == 5 && mapped.doseIDsAtRefill == ["old-dose"] && mapped.notes == "My pen")
        for unit in PeptideUnits.all {
            let dose = PeptideDose(product: plan.product, amountMg: 2, day: "2026-10-13", time: .now, unit: unit)
            let mapped = try #require(LiveMapper.peptideDose(dose.payload, vials: [vial], doseCalculator: false))
            #expect(mapped.amountMg == 2 && mapped.unit == unit && mapped.drawML == nil)
        }
    }
}
