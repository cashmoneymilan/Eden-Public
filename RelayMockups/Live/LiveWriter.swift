import Foundation
import Observation

@MainActor @Observable
final class LiveWriter {
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var worker: Task<Void, Never>?
    /// Also forwarded to the account screen's existing error presentation; no capture/UI dependency.
    var issue: String? { didSet { if let issue { store?.live?.issue = issue } } }
    private var test: Bool { LaunchArgs.has("--live-test") || LaunchArgs.value("--live-selftest") != nil }

    init(store: AppStore) { self.store = store; observeQueue() }

    private func observeQueue() {
        guard let live = store?.live else { return }
        withObservationTracking { _ = live.receipts; _ = live.cache.outbox } onChange: { [weak self] in
            Task { @MainActor in
                self?.settle(); self?.store?.resolveSavedLabels(); self?.observeQueue()
                self?.resume()
            }
        }
    }

    func submit(_ writes: [LiveWrite]) {
        guard let store, store.live != nil else { return }
        for var write in writes {
            write.createdAt = write.createdAt ?? store.clock.now
            store.liveWrites.append(write)
            stamp(write, serverID: write.serverID, revision: write.revision)
        }
        store.save() // Persist request identities before the first suspension.
        resume()
    }

    func canCancelUnsent(_ write: LiveWrite) -> Bool {
        guard let store, let live = store.live else { return true }
        if store.liveWrites.first(where: { $0.requestID == write.requestID })?.settled == true { return false }
        if let queued = live.cache.outbox.first(where: { $0.id == write.requestID }) {
            return queued.state == .queued && queued.attempts == 0
        }
        return live.requestState(for: write.requestID) == nil
    }

    func revert(_ writes: [LiveWrite]) {
        guard let store else { return }
        for write in writes {
            if write.cancelOnlyUndo == true {
                guard canCancelUnsent(write), store.live?.cancelUnsentQueued(id: write.requestID) != false else { continue }
            }
            if let i = store.liveWrites.firstIndex(where: { $0.requestID == write.requestID }) {
                store.liveWrites[i].reverted = true
            } else {
                var restored = write; restored.reverted = true
                store.liveWrites.append(restored)
            }
            // Only creates disappear. The local Undo has already restored updates and removals.
            if write.previous == nil && !write.removal { removeLocal(write) }
        }
        store.save()
        resume()
    }

    /// Drops finished writes older than a week that no unfinished write still builds on, so the log stays small.
    private func prune() {
        guard let store, worker == nil else { return } // the sender walks liveWrites by index
        let cutoff = store.clock.now.addingTimeInterval(-7 * 86_400)
        let pending = store.liveWrites.filter { !$0.finished }
        let lotReferences = pending.compactMap { write -> String? in
            guard case .record("grocery-events", let payload) = write.content,
                  payload["lot_id"].string.hasPrefix("pending:") else { return nil }
            return String(payload["lot_id"].string.dropFirst(8))
        }
        let needed = Set(pending.compactMap(\.previousRequestID) + lotReferences)
        let before = store.liveWrites.count
        store.liveWrites.removeAll { $0.finished && ($0.createdAt ?? .distantPast) < cutoff && !needed.contains($0.requestID) }
        if store.liveWrites.count != before { store.save() }
    }

    /// Called before mapping so a receipt and its server row replace the same local record.
    func settle() {
        guard let store, let live = store.live else { return }
        defer { prune() }
        for i in store.liveWrites.indices {
            var write = store.liveWrites[i]
            for command in write.commands + write.undoCommands {
                if case .failed(let message, _) = live.requestState(for: command.id), issue != message { issue = message }
            }
            if let id = recordID(live.requestState(for: write.requestID)) {
                write.serverID = id; write.settled = true
                let acknowledged = write.commands.last?.correction?["expected_revision"].number.map { Int($0) + 1 } ?? 1
                let readback = row(resource: write.resource, id: id)
                write.revision = readback?["request_id"].string == write.requestID
                    ? max(readback?["revision"].number.map(Int.init) ?? acknowledged, acknowledged) : acknowledged
                store.liveWrites[i] = write
                if !write.reverted, isLatest(write) { stamp(write, serverID: id, revision: write.revision) }
            }
        }
        // Receipts can outlive this writer (including an app update); settle persisted local request IDs too.
        for receipt in live.receipts {
            guard let id = recordID(receipt.state) else { continue }
            let rev = revision(resource: receipt.resource, id: id) ?? 1
            for i in store.food.entries.indices where store.food.entries[i].requestID == receipt.requestID {
                store.food.entries[i].serverID = id; store.food.entries[i].revision = rev
            }
            for i in store.training.history.indices where store.training.history[i].requestID == receipt.requestID {
                store.training.history[i].serverID = id; store.training.history[i].revision = rev
            }
            for i in store.care.doses.indices where store.care.doses[i].requestID == receipt.requestID {
                store.care.doses[i].serverID = id; store.care.doses[i].revision = rev
            }
            for i in store.care.checkIns.indices where store.care.checkIns[i].requestID == receipt.requestID {
                store.care.checkIns[i].serverID = id; store.care.checkIns[i].revision = rev
            }
            for i in store.body.weighIns.indices where store.body.weighIns[i].requestID == receipt.requestID {
                store.body.weighIns[i].serverID = id; store.body.weighIns[i].revision = rev
            }
            for i in store.care.journal.indices where store.care.journal[i].requestID == receipt.requestID {
                store.care.journal[i].serverID = id; store.care.journal[i].revision = rev
            }
        }
    }

    /// Preserve optimistic edits/removals while refresh reads an older server revision.
    func overlay() {
        guard let store, let live = store.live else { return }
        for write in store.liveWrites where isLatest(write) {
            if write.reverted {
                if write.isPantryWrite {
                    if !write.undoFinished, let before = write.pantryBefore { store.groceries.replacePantry(before) }
                    else if write.previous == nil && write.resource == "grocery-lots" { removeLocal(write) }
                    continue
                }
                if write.resource == "targets", let before = write.targetsBefore,
                   live.cache.workspace["summary"]["targets"]["record_id"].string == write.serverID {
                    store.food.targets = before
                    store.food.targetsSource = write.targetsSourceBefore; store.food.effectiveDate = write.targetsDateBefore
                }
                if write.previous == nil && !write.removal { removeLocal(write) }
                else if (write.resource == "shopping" || write.isPeptide || write.target.hasPrefix("goal:") || write.target.hasPrefix("goal-value:")), !write.undoFinished, let previous = write.previous {
                    var restored = write; restored.content = previous
                    restoreLocal(restored)
                    if let i = store.groceries.shopping.firstIndex(where: { $0.id == write.groceryID }) {
                        store.groceries.shopping[i].requestID = write.previousRequestID
                    }
                }
                continue
            }
            if write.removal { removeLocal(write); continue }
            // Native pantry is a stock projection: a settled lot can be absent because it was used up.
            // Replaying an old lot snapshot here would resurrect it after a later count/consumption.
            if write.isPantryWrite, write.settled, live.cache.groceries != nil { continue }
            let row = write.serverID.flatMap { row(resource: write.resource, id: $0) }
            if let row, row["request_id"].string == write.requestID
                || (write.settled && (row["revision"].number ?? 0) >= Double(write.revision ?? Int.max)) { continue }
            if case .failed(let message, _) = live.requestState(for: write.requestID) { issue = message }
            var overlay = write
            if overlay.serverID == nil, let previous = write.previousRequestID,
               let saved = store.liveWrites.first(where: { $0.requestID == previous }), saved.settled {
                overlay.serverID = saved.serverID; overlay.revision = saved.revision
            }
            restoreLocal(overlay)
        }
        settle()
        if let issue { live.issue = issue }
        resume()
    }

    /// Set when work arrives while the sender is running; the sender then makes one more pass.
    private var needsPass = false

    func resume() {
        guard worker == nil else { needsPass = true; return }
        worker = Task { [weak self] in
            guard let self, let store = self.store else { return }
            // Iterate by index: actions arriving while the queue is awaiting readback are included.
            // An Undo can mark an earlier write reverted after the loop has passed it, so go round again.
            repeat {
                self.needsPass = false
                var i = 0
                while i < store.liveWrites.count {
                    let write = store.liveWrites[i]
                    if write.reverted && !write.undoFinished { await undo(write) }
                    else if !write.reverted && !write.undoFinished && !write.settled {
                        if write.commands.isEmpty { await send(write) }
                        else if store.live?.requestState(for: write.requestID) == nil {
                            if await store.live?.submitInOrder(write.commands) == false { self.issue = store.live?.issue }
                        }
                    }
                    i += 1
                }
            } while self.needsPass
            self.settle(); store.save(); self.worker = nil
        }
    }

    private func send(_ original: LiveWrite) async {
        guard let store, let live = store.live else { return }
        var write = original
        if let previous = write.previousRequestID {
            if let id = await settledID(previous) {
                write.serverID = id
                settle()
                write.revision = max(write.revision ?? 1,
                    store.liveWrites.last(where: { $0.requestID == previous })?.revision ?? 1)
            } else if let pending = store.liveWrites.first(where: { $0.requestID == previous }), !pending.settled {
                if write.removal {
                    guard await cancel(pending) else {
                        issue = "The entry is still saving. Its removal will follow after Life responds."; return
                    }
                    if pending.resource == "grocery-lots" {
                        for dependent in store.liveWrites where !dependent.settled && !dependent.reverted {
                            guard case .record("grocery-events", let payload) = dependent.content,
                                  payload["lot_id"].string == "pending:" + previous else { continue }
                            if await cancel(dependent) { update(dependent.requestID) { $0.reverted = true; $0.undoFinished = true } }
                        }
                    }
                    update(previous) { $0.reverted = true; $0.undoFinished = true }
                    // Cancelling a queued edit does not remove its already-saved underlying record.
                    if let existing = write.serverID ?? pending.serverID {
                        write.serverID = existing
                        write.revision = max(write.revision ?? 1, pending.revision ?? 1)
                        write.previousRequestID = nil
                    } else {
                        update(write.requestID) { $0.undoFinished = true }
                        return
                    }
                } else {
                    issue = "Your earlier save is still waiting. This change will follow it after a refresh."
                    return
                }
            }
        }
        // An injection can follow a vial mixed offline. Resolve the create receipt before sending its foreign key.
        if case .record(let resource, let payload) = write.content, resource == "peptides",
           let localVialID = LiveCatalog.text(payload["vial_id"]),
           let create = store.liveWrites.first(where: { $0.resource == "peptide-vials" && $0.peptideLocalID == localVialID && $0.previous == nil }) {
            let resolved = create.serverID != nil ? create.serverID : await settledID(create.requestID)
            guard let id = resolved else {
                issue = "The vial is still saving. Its injection will follow after a refresh."; return
            }
            var p = payload.object; p["vial_id"] = .string(id)
            write.content = .record(resource: resource, payload: .object(p))
        }
        if case .record(let resource, let payload) = write.content, resource == "grocery-events",
           payload["lot_id"].string.hasPrefix("pending:") {
            guard let id = await settledID(String(payload["lot_id"].string.dropFirst(8))) else {
                issue = "The pantry item is still saving. Its count will follow after a refresh."; return
            }
            var p = payload.object; p["lot_id"] = .string(id)
            write.content = .record(resource: resource, payload: .object(p))
            write.pantryAfter?.serverID = id
        }
        // Pending plan-item IDs are stable request references, never sent as server IDs.
        if case .record(let resource, let payload) = write.content,
           payload["plan_item_id"].string.hasPrefix("pending:") {
            guard let id = await settledID(String(payload["plan_item_id"].string.dropFirst(8))) else {
                issue = "The plan item is still saving. Its tick will follow after a refresh."; return
            }
            var p = payload.object; p["plan_item_id"] = .string(id)
            write.content = .record(resource: resource, payload: .object(p))
        }
        guard store.liveWrites.first(where: { $0.requestID == write.requestID })?.reverted == false else { return }
        write.commands = LiveCommands.build(write, foods: LiveCatalog.foods, library: FoodLibrary.all,
                                            test: test, appName: Variant.current.appName)
        update(write.requestID) { $0 = write }; store.save()
        let accepted = await live.submitInOrder(write.commands)
        if !accepted { issue = live.issue ?? "Life couldn't save this change." }
        settle()
        // Undo may have arrived during the send; don't wait for another action/refresh.
        if let latest = store.liveWrites.first(where: { $0.requestID == write.requestID }), latest.reverted { await undo(latest) }
    }

    private func undo(_ original: LiveWrite) async {
        guard let store, let live = store.live else { return }
        var write = original
        if write.cancelOnlyUndo == true {
            guard canCancelUnsent(write), await cancel(write) else {
                issue = "This food has already been cleared on Life; it cannot be restored."; return
            }
            update(write.requestID) { $0.undoFinished = true }
            return
        }
        if !write.undoCommands.isEmpty {
            if await live.submitInOrder(write.undoCommands) { update(write.requestID) { $0.undoFinished = true } }
            else { issue = live.issue ?? "Life couldn't undo this change." }
            return
        }
        let state = live.requestState(for: write.requestID)
        let saved = recordID(state) ?? (write.settled ? write.serverID : nil)
        if saved == nil, state != .sending {
            // Nothing has left the device. Cancel dependents first, then unused estimate foods.
            guard await cancel(write) else {
                issue = "Life may have received this save. Undo will wait for its receipt; refresh to try again."; return
            }
            if write.removal, let previous = write.previous,
               let priorID = write.previousRequestID,
               store.liveWrites.first(where: { $0.requestID == priorID })?.reverted == true {
                // Removal discarded a queued create. Undo must enqueue a fresh create as well.
                var inverse = LiveWrite(target: write.target, content: previous)
                let pantryCount = preparePantryInverse(write, inverse: &inverse)
                inverse.commands = LiveCommands.build(inverse, foods: LiveCatalog.foods, library: FoodLibrary.all,
                                                       test: test, appName: Variant.current.appName)
                store.liveWrites.append(inverse)
                if let pantryCount { store.liveWrites.append(pantryCount) }
                if !store.care.recreateGoal(write, as: inverse) { removeLocal(write) }; restoreLocal(inverse)
                update(write.requestID) { $0.undoCommands = inverse.commands }
                store.save()
                if await live.submitInOrder(inverse.commands) { update(write.requestID) { $0.undoFinished = true } }
                else { issue = live.issue ?? "Life couldn't restore this entry." }
            } else { update(write.requestID) { $0.undoFinished = true } }
            return
        }
        let settled = saved == nil ? await settledID(write.requestID) : saved
        guard let id = settled else {
            issue = "Undo is waiting for Life to finish saving. Refresh to try again."; return
        }
        settle()
        write = store.liveWrites.first(where: { $0.requestID == write.requestID }) ?? write
        // Use this write's acknowledged revision. A later edit must conflict rather than be overwritten.
        let rev = write.revision ?? 1
        if let previous = write.previous {
            // Corrections restore the earlier values. A removed Care record cannot be unvoided:
            // restore it as a new record, preserving the original record's history on the server.
            var inverse = LiveWrite(target: write.target, content: previous,
                                    serverID: write.removal ? nil : id, revision: rev)
            let pantryCount = preparePantryInverse(write, inverse: &inverse)
            inverse.commands = LiveCommands.build(inverse, foods: LiveCatalog.foods, library: FoodLibrary.all,
                                                   test: test, appName: Variant.current.appName)
            write.undoCommands = inverse.commands
            store.liveWrites.append(inverse)
            if let pantryCount { store.liveWrites.append(pantryCount) }
            if write.removal, !store.care.recreateGoal(write, as: inverse) { removeLocal(write) }
            restoreLocal(inverse)
        } else {
            write.undoCommands = [LiveCommands.void(requestID: "lifeproto-" + UUID().uuidString.lowercased(),
                resource: write.resource, id: id, revision: rev, reason: "Undone in \(Variant.current.appName)", test: test)]
        }
        update(write.requestID) { $0.undoCommands = write.undoCommands }; store.save()
        if await live.submitInOrder(write.undoCommands) { update(write.requestID) { $0.undoFinished = true } }
        else { issue = live.issue ?? "Life couldn't undo this change." }
    }

    private func preparePantryInverse(_ write: LiveWrite, inverse: inout LiveWrite) -> LiveWrite? {
        guard let store, write.resource == "grocery-lots", var row = write.pantryBefore else { return nil }
        inverse.pantryAfter = row
        guard write.removal else { return nil }
        row.serverID = nil; row.revision = nil; row.id = "local:" + UUID().uuidString
        row.requestID = inverse.requestID; inverse.pantryAfter = row
        guard let amount = row.remaining else { return nil }
        return ActionRegistry(store: store).pantryCount(row, quantity: amount, before: nil)
    }

    private func settledID(_ request: String) async -> String? {
        guard let live = store?.live else { return nil }
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        repeat {
            if let id = recordID(live.requestState(for: request)) { return id }
            if let w = store?.liveWrites.last(where: { $0.requestID == request }), let id = w.serverID, w.settled { return id }
            guard live.requestState(for: request) == .sending else { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        } while ContinuousClock.now < deadline
        return nil
    }
    private func cancel(_ write: LiveWrite) async -> Bool {
        guard let live = store?.live else { return false }
        if let item = live.cache.outbox.first(where: { $0.id == write.requestID }) {
            switch item.state {
            case .failed: break
            case .queued where item.attempts == 0: break
            default: return false // Sending/retry may already have reached the server.
            }
        } else if recordID(live.requestState(for: write.requestID)) != nil { return false }
        for command in write.commands.reversed() {
            // Barcode prerequisites are shared across scans. Undoing one intake must not strand another.
            if command.resource == "foods", store?.liveWrites.contains(where: { other in
                guard other.requestID != write.requestID, !other.reverted else { return false }
                if case .food(let entry) = other.content {
                    return entry.items.contains { $0.capture?.requestID == command.id }
                }
                return false
            }) == true { continue }
            _ = await discard(command.id)
        }
        return true
    }

    private func discard(_ request: String) async -> Bool {
        guard let live = store?.live else { return false }
        if live.requestState(for: request) == nil { return true }
        return await live.discardQueued(id: request)
    }
    private func recordID(_ state: RequestState?) -> String? {
        switch state { case .saved(let id), .needsAnswer(let id, _): id; default: nil }
    }
    private func row(resource: String, id: String) -> JSONValue? {
        guard let store, let live = store.live else { return nil }
        let rows: [JSONValue]
        switch resource {
        case "weigh-ins": rows = live.cache.body?["appWeighIns"]["records"].array ?? []
        case "targets": rows = store.liveExtras.targets?["records"].array ?? []
        case "workouts": rows = live.cache.training?["records"].array ?? []
        case "shopping": rows = live.cache.groceries?["shopping"].array ?? []
        case "grocery-lots": rows = live.cache.groceries?["pantry"].array ?? []
        case "plan-items": rows = store.liveExtras.care?["planItems"].array ?? []
        case "checkins": rows = (store.liveExtras.care?["checkins"].array ?? []) + (store.liveExtras.care?["habitChecks"].array ?? [])
        case "journal": rows = store.liveExtras.care?["journal"].array ?? []
        default: rows = live.records(resource)
        }
        return rows.first { $0["id"].string == id }
    }
    private func revision(resource: String, id: String) -> Int? { row(resource: resource, id: id)?["revision"].number.map(Int.init) }
    private func update(_ request: String, _ change: (inout LiveWrite) -> Void) {
        guard let store, let i = store.liveWrites.firstIndex(where: { $0.requestID == request }) else { return }
        change(&store.liveWrites[i])
    }

    private func isLatest(_ write: LiveWrite) -> Bool {
        guard let writes = store?.liveWrites, let index = writes.firstIndex(where: { $0.requestID == write.requestID }) else { return true }
        return !writes.dropFirst(index + 1).contains {
            $0.target == write.target || $0.previousRequestID == write.requestID
                || (write.serverID != nil && $0.serverID == write.serverID)
        }
    }

    private func stamp(_ w: LiveWrite, serverID: String?, revision: Int?) {
        guard let store else { return }
        if w.target.hasPrefix("half-saved:") { return }
        if w.isPeptide { store.care.stampPeptide(w, serverID: serverID, revision: revision); return }
        store.care.stampGoal(w, serverID: serverID, revision: revision)
        switch w.content {
        case .food(let e):
            for i in store.food.entries.indices where store.food.entries[i].id == e.id || store.food.entries[i].requestID == w.requestID {
                store.food.entries[i].requestID = w.requestID; store.food.entries[i].serverID = serverID; store.food.entries[i].revision = revision
            }
        case .workout(let e):
            for i in store.training.history.indices where store.training.history[i].id == e.id || store.training.history[i].requestID == w.requestID {
                store.training.history[i].requestID = w.requestID; store.training.history[i].serverID = serverID; store.training.history[i].revision = revision
            }
        case .dose(let e):
            for i in store.care.doses.indices where store.care.doses[i].id == e.id || store.care.doses[i].requestID == w.requestID {
                store.care.doses[i].requestID = w.requestID; store.care.doses[i].serverID = serverID; store.care.doses[i].revision = revision
            }
        case .checkIn(let e):
            for i in store.care.checkIns.indices where store.care.checkIns[i].day == e.day {
                store.care.checkIns[i].requestID = w.requestID; store.care.checkIns[i].serverID = serverID; store.care.checkIns[i].revision = revision
            }
        case .weighIn(let e):
            for i in store.body.weighIns.indices where store.body.weighIns[i].id == e.id || store.body.weighIns[i].requestID == w.requestID {
                store.body.weighIns[i].requestID = w.requestID; store.body.weighIns[i].serverID = serverID; store.body.weighIns[i].revision = revision
            }
        case .journal(let e):
            for i in store.care.journal.indices where store.care.journal[i].id == e.id || store.care.journal[i].requestID == w.requestID {
                store.care.journal[i].requestID = w.requestID; store.care.journal[i].serverID = serverID; store.care.journal[i].revision = revision
            }
        case .record(let resource, let p):
            if resource == "grocery-lots", var row = w.pantryAfter ?? w.pantryBefore,
               let current = store.groceries.pantryRow(row) {
                row = current; row.serverID = serverID ?? row.serverID; row.revision = revision ?? row.revision
                row.requestID = w.requestID; store.groceries.replacePantry(row)
            }
            if resource == "shopping" { store.groceries.stamp(w, serverID: serverID, revision: revision) }
            if resource == "plan-items", let id = serverID {
                for i in store.care.planItemIDs.indices where store.care.planItemIDs[i] == "pending:" + w.requestID {
                    store.care.planItemIDs[i] = id
                }
                if p["kind"].string == "supplement", let i = store.care.supplements.firstIndex(where: { $0.id == p["product_id"].string }) {
                    store.care.supplements[i].serverID = id; store.care.supplements[i].revision = revision
                    store.care.supplements[i].requestID = w.requestID
                }
            }
        }
    }

    private func removeLocal(_ w: LiveWrite) {
        guard let store else { return }
        let saved = store.liveWrites.last(where: { $0.requestID == w.requestID })?.serverID ?? w.serverID
        if w.target.hasPrefix("half-saved:") {
            if let id = saved { store.hideHalfSavedLocally([id]) }
            return
        }
        if w.isPantryWrite {
            // Counts are separate events; voiding one must never delete its lot locally.
            if w.resource == "grocery-lots", var row = w.pantryAfter ?? w.pantryBefore {
                row.serverID = saved ?? row.serverID; store.groceries.removePantry(row)
            }
            return
        }
        if w.isPeptide { store.care.removePeptide(w, serverID: saved); return }
        store.care.removeGoalWrite(w, serverID: saved)
        func matches(_ local: UUID, _ request: String?, _ server: String?, _ original: UUID) -> Bool {
            local == original || request == w.requestID || (saved != nil && server == saved)
        }
        switch w.content {
        case .food(let e): store.food.entries.removeAll { matches($0.id, $0.requestID, $0.serverID, e.id) }
        case .workout(let e): store.training.history.removeAll { matches($0.id, $0.requestID, $0.serverID, e.id) }
        case .dose(let e): store.care.doses.removeAll { matches($0.id, $0.requestID, $0.serverID, e.id) }
        case .checkIn(let e): store.care.checkIns.removeAll { matches($0.id, $0.requestID, $0.serverID, e.id) }
        case .weighIn(let e): store.body.weighIns.removeAll { matches($0.id, $0.requestID, $0.serverID, e.id) }
        case .journal(let e): store.care.journal.removeAll { matches($0.id, $0.requestID, $0.serverID, e.id) }
        case .record(let resource, let p):
            if resource == "shopping" { store.groceries.remove(w, serverID: saved); return }
            if resource == "plan-items" {
                if let i = store.care.planItemIDs.firstIndex(where: { $0 == saved && saved != nil || $0 == "pending:" + w.requestID }) {
                    store.care.commandments.remove(at: i); store.care.planItemIDs.remove(at: i)
                    store.care.done = store.care.done.mapValues { Set($0.compactMap { $0 == i ? nil : ($0 > i ? $0 - 1 : $0) }) }
                }
                if p["kind"].string == "supplement" { store.care.supplements.removeAll { $0.id == p["product_id"].string } }
            } else if p["kind"].string == "habit", let i = store.care.planItemIDs.firstIndex(of: p["plan_item_id"].string) {
                store.care.setDone(i, false, day: p["date"].string)
            }
        }
    }

    private func restoreLocal(_ w: LiveWrite) {
        guard let store else { return }
        if w.target.hasPrefix("half-saved:") { return }
        if w.isPeptide {
            var resolved = w
            if case .record(let resource, let payload) = w.content, resource == "peptides",
               let create = store.liveWrites.first(where: { $0.resource == "peptide-vials" && $0.peptideLocalID == payload["vial_id"].string && $0.previous == nil }),
               let id = create.serverID {
                var p = payload.object; p["vial_id"] = .string(id)
                resolved.content = .record(resource: resource, payload: .object(p))
            }
            store.care.restorePeptide(resolved, doseCalculator: store.settings.doseCalculator); return
        }
        if w.isPantryWrite {
            if var row = w.pantryAfter {
                if w.resource == "grocery-lots" {
                    row.serverID = w.serverID ?? row.serverID; row.revision = w.revision ?? row.revision; row.requestID = w.requestID
                } else if let current = store.groceries.pantryRow(row) {
                    // A count only changes quantity, not a name edited since its snapshot.
                    let amount = row.remaining; row = current; row.remaining = amount; row.toCheck = false
                }
                if row.remaining == 0 { store.groceries.removePantry(row) } else { store.groceries.replacePantry(row) }
            }
            return
        }
        if w.resource == "shopping" { store.groceries.restore(w); return }
        if case .record(let resource, let p) = w.content, resource == "plan-items" {
            if let i = store.care.planItemIDs.firstIndex(where: {
                ($0 == w.serverID && w.serverID != nil) || $0 == "pending:" + w.requestID
                    || (w.previousRequestID != nil && $0 == "pending:" + w.previousRequestID!)
            }) {
                store.care.commandments[i] = p["title"].string
            } else {
                store.care.commandments.append(p["title"].string)
                store.care.planItemIDs.append(w.serverID ?? "pending:" + w.requestID)
            }
            if p["kind"].string == "supplement" {
                let parts = LiveCommands.scheduleParts(p["schedule"])
                let supplement = Supplement(id: p["product_id"].string, name: p["title"].string,
                    dose: parts?.dose ?? "", timing: parts?.timing ?? p["schedule"]["type"].string,
                    aliases: [p["title"].string.lowercased()], serverID: w.serverID, revision: w.revision, requestID: w.requestID)
                if let i = store.care.supplements.firstIndex(where: { $0.id == supplement.id }) { store.care.supplements[i] = supplement }
                else { store.care.supplements.append(supplement) }
            }
            store.care.restoreGoalWrite(w)
            stamp(w, serverID: w.serverID, revision: w.revision)
            return
        }
        removeLocal(w)
        switch w.content {
        case .food(let e): store.food.entries.append(e)
        case .workout(let e): store.training.history.append(e)
        case .dose(let e): store.care.doses.append(e)
        case .checkIn(let e): store.care.checkIns.removeAll { $0.day == e.day }; store.care.checkIns.append(e)
        case .weighIn(let e): store.body.weighIns.append(e)
        case .journal(let e): store.care.journal.append(e)
        case .record(let resource, let p):
            if resource == "targets" {
                store.food.targets = FoodModel.Targets(kcal: p["kcal"].number ?? 0, protein: p["protein_g"].number ?? 0,
                    proteinFloor: p["protein_floor_g"].number ?? 0, carbs: p["carbs_g"].number ?? 0, fat: p["fat_g"].number ?? 0,
                    carbsSpecified: p["carbs_g"].number == nil ? false : nil, fatSpecified: p["fat_g"].number == nil ? false : nil, schedule: TargetSchedule.decode(p["schedule"]))
                store.food.targetsSource = "app"; store.food.effectiveDate = p["effective_date"].string
            }
            if resource == "checkins", p["kind"].string == "habit", let i = store.care.planItemIDs.firstIndex(of: p["plan_item_id"].string) {
                store.care.setDone(i, true, day: p["date"].string)
            }
        }
        store.care.restoreGoalWrite(w)
        stamp(w, serverID: w.serverID, revision: w.revision)
    }
}
