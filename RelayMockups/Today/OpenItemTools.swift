import Foundation

extension ToolRunner {
    func openItemsJSON() -> [String: Any] {
        let items = OpenItems.compute(store: store, now: store.now)
        return ["items": items.map { item -> [String: Any] in
            ["id": item.id, "kind": item.kind.name, "title": item.title,
             "detail": item.detail as Any? ?? NSNull(), "actions": item.actions.map(\.label)]
        }, "backlog_count": items.filter(\.backlog).count]
    }

    func proposeResolveItems(_ args: [String: Any], _ label: String) throws -> ToolOutcome {
        let items = OpenItems.compute(store: store, now: store.now)
        guard let ids = args["ids"] as? [String], !ids.isEmpty, Set(ids).count == ids.count,
              let answer = args["answer"] as? String, ["primary", "secondary", "clear"].contains(answer) else {
            throw EngineSpecError.invalid("Provide distinct ids and answer primary, secondary or clear.")
        }
        let unknown = ids.filter { id in !items.contains { $0.id == id } }
        guard unknown.isEmpty else {
            throw EngineSpecError.invalid("Unknown ids: \(unknown.joined(separator: ", ")). Current ids: \(items.map(\.id).joined(separator: ", ")).")
        }
        var resolved: [ResolvedItem] = [], rows: [Proposal.Row] = []
        for id in ids {
            let item = items.first { $0.id == id }!
            let choices: [OpenItem.Action]
            if answer == "clear", item.kind == .halfSaved {
                choices = [.init(label: "Not needed", effect: .resolveHalfSaved(ids: [id], how: .void))]
            } else if answer == "clear", item.kind == .groceries {
                choices = OpenItems.groceryActions(store: store, now: store.now)
            } else {
                let index = answer == "secondary" ? 1 : 0
                guard item.actions.indices.contains(index), answer != "clear" else {
                    throw EngineSpecError.invalid("There isn't a safe \(answer) answer for \(item.title).")
                }
                choices = [item.actions[index]]
            }
            guard !choices.isEmpty else { throw EngineSpecError.invalid("Open Groceries to check the remaining quantities first.") }
            for choice in choices {
                switch choice.effect {
                case .perform, .resolveHalfSaved: break
                default: throw EngineSpecError.invalid("\(choice.label) opens a screen. Use open_screen instead.")
                }
                resolved.append(.init(id: id, effect: choice.effect))
                rows.append(.init(label: item.title, old: "Open", new: choice.label))
            }
        }
        return proposed(Proposal(kind: .remove, title: "Close open items", rows: rows,
                                 note: "Nothing is deleted from history.", payload: .resolveOpenItems(resolved)), [:], label)
    }
}
