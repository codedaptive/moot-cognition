import Foundation
import Testing
import CorpusKit
import SynapseKit
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

// SpanEncoderDeadLaneTests: the suite, and fatal and transient recall- and bulk-lane loads.

@Suite struct SpanEncoderDeadLaneTests {
    @Test(arguments: [EncoderError.deadlineExceeded("load timed out"), .modelDead("load dead")])
    func fatalLoadTurnsLaneOffAndPreventsReload(error: EncoderError) async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setTestEncoderEnvironment([:])
        await kit.setTestEncoderBatchRead { _ in 8 }
        let resolver = DeadLaneDirectory()
        await kit.setModelDirectoryResolver(resolver)
        let builds = DeadLaneBuilds()
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { _, _ in try await builds.fail(error) }
        #expect(await builds.count == 1)
        #expect(resolver.count == 1)
        #expect(await kit.registeredSpanEncoder(for: handle) is DeadSpanEncoderLane)
        #expect(await kit.spanEncoder(for: handle, lane: .recall) == nil)
        #expect(await kit.spanEncoder(for: handle, lane: .bulk) == nil)
        #expect(await kit.encoderPlacements(for: handle).filter { $0.kind == .span }.isEmpty)
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in await builds.make(spec) }
        #expect(await builds.count == 1)
        #expect(resolver.count == 1)
    }

    @Test func nonFatalLoadRemainsRetryable() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setTestEncoderEnvironment([:])
        await kit.setTestEncoderBatchRead { _ in 8 }
        await kit.setModelDirectoryResolver(DeadLaneDirectory())
        let builds = DeadLaneBuilds()
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { _, _ in
            try await builds.fail(.loadFailed("temporary"))
        }
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == nil)
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in await builds.make(spec) }
        #expect(await builds.count == 2)
        #expect(await kit.registeredSpanEncoder(for: handle) != nil)
    }

    @Test(arguments: [EncoderError.deadlineExceeded("bulk late"), .modelDead("bulk dead")])
    func fatalBulkLoadTurnsBothLanesOff(error: EncoderError) async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setTestEncoderEnvironment([:])
        await kit.setTestEncoderBatchRead { _ in 8 }
        await kit.setModelDirectoryResolver(DeadLaneDirectory())
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .gpu, bulk: .cpu))
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in ScriptedSpanEncoder(spec: spec) }
        await kit.setTestBulkSpanEncoderMaker { _, _ in throw error }
        #expect(await kit.spanEncoder(for: handle, lane: .bulk) == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) != nil)
        #expect(await kit.spanEncoder(for: handle, lane: .recall) == nil)
    }

    @Test func nonFatalBulkLoadLeavesLaneLive() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setTestEncoderEnvironment([:])
        await kit.setTestEncoderBatchRead { _ in 8 }
        await kit.setModelDirectoryResolver(DeadLaneDirectory())
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .gpu, bulk: .cpu))
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in ScriptedSpanEncoder(spec: spec) }
        await kit.setTestBulkSpanEncoderMaker { _, _ in throw EncoderError.engineRefused("transient") }
        #expect(await kit.spanEncoder(for: handle, lane: .bulk) == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == nil)
        #expect(await kit.spanEncoder(for: handle, lane: .recall) != nil)
    }

    @Test func overrunTurnsOffLaneForConcurrentBulkWaiters() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setTestEncoderEnvironment([:])
        await kit.setTestEncoderBatchRead { _ in 8 }
        await kit.setModelDirectoryResolver(DeadLaneDirectory())
        await kit.setEncoderComputeUnits(EncoderComputeUnits(compute: .gpu, bulk: .cpu))
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in ScriptedSpanEncoder(spec: spec) }
        let builds = DeadLaneBuilds()
        let (makerRelease, makerGate) = AsyncStream<Void>.makeStream()
        let (started, startedSignal) = AsyncStream<Void>.makeStream()
        let (makerStarted, makerStartedSignal) = AsyncStream<Void>.makeStream()
        defer { makerGate.finish(); startedSignal.finish(); makerStartedSignal.finish() }
        await kit.setTestBulkSpanEncoderMaker { spec, _ in
            await builds.mark()
            makerStartedSignal.yield(())
            for await _ in makerRelease {}
            return ScriptedSpanEncoder(spec: spec)
        }
        let gated = gatedBulkEncoderWait(bound: .seconds(1))
        let wait = gated.wait
        @Sendable func request(_ isolatedKit: isolated GeniusLocusKit) async -> (any SpanEncoder)? {
            startedSignal.yield(())
            return await isolatedKit.spanEncoder(for: handle, lane: .bulk, wait: wait)
        }
        async let first = request(kit)
        async let second = request(kit)
        var requests = started.makeAsyncIterator()
        _ = await requests.next()
        _ = await requests.next()
        var makers = makerStarted.makeAsyncIterator()
        _ = await makers.next()
        var entries = gated.entries.makeAsyncIterator()
        try #require(await entries.next())
        try #require(await entries.next())
        gated.overrun()
        let (a, b) = await (first, second)
        #expect(a == nil)
        #expect(b == nil)
        #expect(await builds.count == 1)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) != nil)
        #expect(await kit.spanEncoder(for: handle, lane: .recall) == nil)
        makerGate.finish()
    }
}
