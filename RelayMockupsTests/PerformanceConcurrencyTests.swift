import Foundation
import Observation
import Testing
import os
@testable import RelayMockups

@MainActor struct PerformanceConcurrencyTests {
    @Observable fileprivate final class Input { var value = 1 }

    @Test func cacheHitsStillObserveChangesThroughAnotherCache() {
        let input = Input(), inner = DerivedValue<Int>(), outer = DerivedValue<Int>()
        var builds = 0
        func double() -> Int { inner.read { builds += 1; return input.value * 2 } }
        #expect(double() == 2)
        #expect(outer.read { double() + 1 } == 3)
        #expect(double() == 2 && builds == 1)
        input.value = 4
        #expect(outer.read { double() + 1 } == 9)
        #expect(builds == 2)
    }

    @Test func overlappingRefreshesWaitForPublicationAndNextRefreshRuns() async {
        let refresh = RefreshCoalescer()
        var gate: CheckedContinuation<Void, Never>?
        var passes = 0, published = false, joining = false
        let first = Task {
            await refresh.run {
                passes += 1
                await withCheckedContinuation { gate = $0 }
                published = true
            }
        }
        while gate == nil { await Task.yield() }
        let second = Task {
            joining = true
            await refresh.run { passes += 1 }
            return published
        }
        while !joining { await Task.yield() }
        gate?.resume()
        await first.value
        #expect(await second.value)
        #expect(passes == 1)
        await refresh.run { passes += 1 }
        #expect(passes == 2)
    }

    @Test func queuedSavesWriteLatestSnapshotOnBackgroundQueue() async throws {
        let writer = SnapshotWriter()
        let gate = DispatchSemaphore(value: 0)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let writes = OSAllocatedUnfairLock(initialState: [Int]())
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            writer.schedule {
                ready.resume()
                gate.wait()
                #expect(!Thread.isMainThread)
                try Data("first".utf8).write(to: url, options: .atomic)
            }
        }
        for version in 1...10 {
            writer.schedule {
                writes.withLock { $0.append(version) }
                try Data(String(version).utf8).write(to: url, options: .atomic)
            }
        }
        gate.signal()
        try await writer.flush()
        #expect(writes.withLock { $0 } == [10])
        #expect(try String(contentsOf: url, encoding: .utf8) == "10")
    }

    @Test func streamBatchesFastDeltasAndDrainsTheTail() async throws {
        var batches: [String] = []
        let buffer = ChatDeltaBuffer { batches.append($0) }
        buffer.receive("one")
        buffer.receive(" two")
        #expect(batches.isEmpty)
        // Yield until the first scheduled delivery (allow a loaded simulator five seconds).
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while batches.isEmpty && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(batches == ["one two"])
        buffer.receive(" three")
        buffer.flush()
        buffer.flush()
        #expect(batches == ["one two", " three"])
    }
}
