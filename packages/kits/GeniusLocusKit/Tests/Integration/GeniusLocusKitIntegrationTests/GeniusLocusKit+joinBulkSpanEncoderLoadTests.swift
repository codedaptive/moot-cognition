import Foundation
import Testing
import CorpusKit
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

private extension GeniusLocusKit {
    func putLoading(_ task: Task<(any SpanEncoder)?, Never>, for handle: EstateHandle) {
        bulkSpanEncoders[handle] = .loading(task)
    }
    func hasBulkSlot(_ handle: EstateHandle) -> Bool { bulkSpanEncoders[handle] != nil }
    func loadedBulk(_ handle: EstateHandle) -> (any SpanEncoder)? {
        if case .loaded(let encoder)? = bulkSpanEncoders[handle] { return encoder }
        return nil
    }
}

@Suite struct JoinBulkSpanEncoderLoadTests {
    @Test func overrunTurnsLaneOff() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let (stream, gate) = AsyncStream<Void>.makeStream()
        defer { gate.finish() }
        let task = Task<(any SpanEncoder)?, Never> { for await _ in stream {}; return nil }
        await kit.putLoading(task, for: handle)
        let gated = gatedBulkEncoderWait(bound: .seconds(7))
        let waiting = Task { await kit.joinBulkSpanEncoderLoad(task, spec: .floor, for: handle, wait: gated.wait) }
        var entries = gated.entries.makeAsyncIterator()
        _ = await entries.next()
        gated.overrun()
        let result = await waiting.value
        #expect(result == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) != nil)
        #expect(await kit.hasBulkSlot(handle) == false)
    }

    @Test func finishedLoadFillsBulkSlot() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let encoder = ScriptedSpanEncoder()
        let task = Task<(any SpanEncoder)?, Never> { encoder }
        await kit.putLoading(task, for: handle)
        let wait = gatedBulkEncoderWait(bound: .seconds(7)).wait
        let result = await kit.joinBulkSpanEncoderLoad(task, spec: .floor, for: handle, wait: wait)
        #expect((result as? ScriptedSpanEncoder) === encoder)
        #expect((await kit.loadedBulk(handle) as? ScriptedSpanEncoder) === encoder)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == nil)
    }

    @Test func finishedLoadAfterCloseReturnsNilWithoutRestoringSlot() async throws {
        let (kit, handle, _, _) = try await makeKit(owner: "bulk-close")
        let (stream, release) = AsyncStream<Void>.makeStream()
        let encoder = ScriptedSpanEncoder()
        let task = Task<(any SpanEncoder)?, Never> { for await _ in stream {}; return encoder }
        await kit.putLoading(task, for: handle)
        let gated = gatedBulkEncoderWait(bound: .seconds(7))
        let waiting = Task { await kit.joinBulkSpanEncoderLoad(task, spec: .floor, for: handle, wait: gated.wait) }
        var entries = gated.entries.makeAsyncIterator()
        _ = await entries.next()
        try await kit.close(handle)
        #expect(await kit.hasBulkSlot(handle) == false)
        release.finish()
        #expect(await waiting.value == nil)
        #expect(await kit.hasBulkSlot(handle) == false)
    }

    @Test func finishedLoadAfterLaneOffReturnsNilWithoutRestoringSlot() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let (stream, release) = AsyncStream<Void>.makeStream()
        let task = Task<(any SpanEncoder)?, Never> { for await _ in stream {}; return ScriptedSpanEncoder() }
        await kit.putLoading(task, for: handle)
        let gated = gatedBulkEncoderWait(bound: .seconds(7))
        let waiting = Task { await kit.joinBulkSpanEncoderLoad(task, spec: .floor, for: handle, wait: gated.wait) }
        var entries = gated.entries.makeAsyncIterator()
        _ = await entries.next()
        let generation = await kit.derivedRebuildGenerations[handle]
        await kit.turnSpanEncoderLaneOff(for: handle, openGeneration: generation, spec: .floor, cause: "dead")
        release.finish()
        #expect(await waiting.value == nil)
        #expect(await kit.hasBulkSlot(handle) == false)
        #expect(await kit.registeredSpanEncoder(for: handle) is DeadSpanEncoderLane)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == "dead")
    }

    @Test func cancelledWaitLeavesLaneAndSlotLive() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let (stream, gate) = AsyncStream<Void>.makeStream()
        defer { gate.finish() }
        let task = Task<(any SpanEncoder)?, Never> { for await _ in stream {}; return nil }
        await kit.putLoading(task, for: handle)
        let gated = gatedBulkEncoderWait(bound: .seconds(7))
        let waiting = Task { await kit.joinBulkSpanEncoderLoad(task, spec: .floor, for: handle, wait: gated.wait) }
        var entries = gated.entries.makeAsyncIterator()
        _ = await entries.next()
        waiting.cancel()
        let result = await waiting.value
        #expect(result == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == nil)
        #expect(await kit.hasBulkSlot(handle))
    }
}
