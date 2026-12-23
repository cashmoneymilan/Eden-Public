import Foundation
import Testing
@testable import RelayMockups

@MainActor struct EdenMemoryTests {
    @Test func addEditRemoveAndPrompt() {
        let m = EdenMemory(url: nil)
        let a = MemoryItem(text: "Left knee: no deep squats", kind: .health, added: .now)
        m.apply(.add(a))
        m.apply(.add(MemoryItem(text: "Cut to 175 lb by March", kind: .goal, added: .now)))
        #expect(m.items.count == 2)
        #expect(m.prompt().contains("- Goal: Cut to 175 lb by March"))
        #expect(m.prompt().contains("- Health: Left knee: no deep squats"))
        // Health comes before goals in the prompt.
        #expect(m.prompt().range(of: "Health:")!.lowerBound < m.prompt().range(of: "Goal:")!.lowerBound)
        m.apply(.edit(id: a.id, text: "Left knee: squats to parallel only", kind: .health))
        #expect(m.items.first { $0.id == a.id }?.text == "Left knee: squats to parallel only")
        m.apply(.remove(a.id))
        #expect(m.items.count == 1)
    }

    @Test func promptRespectsBudgetAndCleanTrims() {
        let m = EdenMemory(url: nil)
        for i in 0..<20 { m.apply(.add(MemoryItem(text: String(repeating: "x", count: 50) + "\(i)", kind: .other, added: .now))) }
        #expect(m.prompt(budget: 200).count < 400)
        #expect(EdenMemory.clean("   ") == nil)
        #expect(EdenMemory.clean(String(repeating: "a", count: 500))?.count == EdenMemory.maxLength)
        #expect(EdenMemory(url: nil).prompt() == "")
    }

    @Test func undoRestoresThroughTheAction() throws {
        let store = AppStore()
        let before = store.memory.items
        let applied = try #require(store.chat.perform(.memory(.add(MemoryItem(text: "Trains Mon Wed Fri at 6 PM", kind: .schedule, added: .now)))))
        #expect(store.memory.items.count == before.count + 1)
        applied.undo()
        #expect(store.memory.items == before)
    }
}

@MainActor struct TemporaryChatTests {
    @Test func temporaryMessagesAreDroppedAndMemoryIsHidden() {
        let store = AppStore()
        store.memory.apply(.add(MemoryItem(text: "Left knee: no deep squats", kind: .health, added: .now)))
        #expect(ChatEngine.instructions(store: store, context: nil).contains("Left knee"))
        store.chat.startTemporary()
        #expect(!ChatEngine.instructions(store: store, context: nil).contains("Left knee"))
        store.chat.endTemporary()
        #expect(store.chat.temporarySince == nil)
        #expect(ChatEngine.instructions(store: store, context: nil).contains("Left knee"))
    }
}
