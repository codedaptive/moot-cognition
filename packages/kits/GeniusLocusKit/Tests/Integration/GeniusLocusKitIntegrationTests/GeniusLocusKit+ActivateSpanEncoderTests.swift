// Span-encoder activation: no make or register when the lane goes off or the
// open changes during the batch read, a live load registered watched, no
// rerank stage without a vector store, and with one the rerank stage
// registered at the manifest's `encoder_head`.

import Foundation
import Testing
import CorpusKit
import LocusKit
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

private struct ActivationDirectory: ModelDirectoryResolving {
    func encoderModelDirectory(for modelID: String) -> URL? { URL(fileURLWithPath: "/test-model") }
}

private actor ActivationBuilds {
    private(set) var count = 0
    func make(_ spec: EncoderModelSpec) -> any SpanEncoder {
        count += 1
        return ScriptedSpanEncoder(spec: spec)
    }
}

@Suite struct ActivateSpanEncoderTests {
    @Test func laneOffDuringBatchReadDoesNotMakeOrReplaceMarker() async throws {
        let kit = GeniusLocusKit()
        let spec = EncoderModelSpec.floor
        let handle = try await kit.openFakeEstate(spec: spec)
        await kit.setEncoderEnvironmentForActivationTest()
        let builds = ActivationBuilds()
        let (started, startedSignal) = AsyncStream<Void>.makeStream()
        let (release, releaseSignal) = AsyncStream<Void>.makeStream()
        await kit.setTestEncoderBatchRead { _ in
            startedSignal.yield(())
            for await _ in release {}
            return 8
        }
        let task = Task { await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in await builds.make(spec) } }
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        let generation = await kit.derivedRebuildGenerations[handle]
        await kit.turnSpanEncoderLaneOff(for: handle, openGeneration: generation, spec: spec, cause: "test")
        releaseSignal.finish()
        await task.value
        #expect(await builds.count == 0)
        #expect(await kit.registeredSpanEncoder(for: handle) is DeadSpanEncoderLane)
        startedSignal.finish()
        await kit.fakeClose(handle)
    }

    @Test func laterOpenDuringBatchReadDoesNotMakeOrRegister() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setEncoderEnvironmentForActivationTest()
        let builds = ActivationBuilds()
        let (started, startedSignal) = AsyncStream<Void>.makeStream()
        let (release, releaseSignal) = AsyncStream<Void>.makeStream()
        await kit.setTestEncoderBatchRead { _ in
            startedSignal.yield(())
            for await _ in release {}
            return 8
        }
        let task = Task { await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in await builds.make(spec) } }
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        await kit.fakeLaterOpen(handle)
        releaseSignal.finish()
        await task.value
        #expect(await builds.count == 0)
        #expect(await kit.registeredSpanEncoder(for: handle) == nil)
        startedSignal.finish()
        await kit.fakeClose(handle)
    }

    @Test func liveActivationRegistersWatchedEncoder() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setEncoderEnvironmentForActivationTest()
        await kit.setTestEncoderBatchRead { _ in 8 }
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in
            ScriptedSpanEncoder(spec: spec, failure: .modelDead("test"))
        }
        let encoder = try #require(await kit.registeredSpanEncoder(for: handle))
        await #expect(throws: EncoderError.self) { try await encoder.encodeQuery("query") }
        #expect(await kit.registeredSpanEncoder(for: handle) is DeadSpanEncoderLane)
        await kit.fakeClose(handle)
    }

    @Test func liveActivationWithoutVectorStoreRegistersNoRerank() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        await kit.setEncoderEnvironmentForActivationTest()
        await kit.setTestEncoderBatchRead { _ in 8 }
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in ScriptedSpanEncoder(spec: spec) }
        let encoder = try #require(await kit.registeredSpanEncoder(for: handle))
        #expect(!(encoder is DeadSpanEncoderLane))
        #expect(await kit.isSpanRerankRegistered(for: handle) == false)
        await kit.fakeClose(handle)
    }

    @Test func liveActivationWithVectorStoreRegistersRerank() async throws {
        // makeKit opens a real estate (the head is a manifest key) and registers its vector store.
        let (kit, handle, _, _) = try await makeKit(owner: "activate-with-store")
        await kit.stubActiveEncoderForActivationTest(.floor)
        await kit.setEncoderEnvironmentForActivationTest()
        await kit.setTestEncoderBatchRead { _ in 8 }
        // 7, not the default 30: the registered head must come from the manifest.
        try await kit.provisionEncoderHead(7, for: handle)
        #expect(await kit.isSpanRerankRegistered(for: handle) == false)
        await kit.activateSpanEncoder(for: handle, seedIfAbsent: false) { spec, _ in ScriptedSpanEncoder(spec: spec) }
        let encoder = try #require(await kit.registeredSpanEncoder(for: handle))
        #expect(!(encoder is DeadSpanEncoderLane))
        #expect(await kit.isSpanRerankRegistered(for: handle) == true)
        #expect(await kit.spanRerankSources[handle]?.head == 7)
    }
}

private extension GeniusLocusKit {
    func setEncoderEnvironmentForActivationTest() {
        setTestEncoderEnvironment([:])
        setModelDirectoryResolver(ActivationDirectory())
    }

    /// The active `encoder_models` row activation reads, as `spec`, without the registry.
    func stubActiveEncoderForActivationTest(_ spec: EncoderModelSpec) {
        let row = EncoderModelRow(
            modelID: spec.modelID, modelVersion: spec.modelVersion, dim: spec.dim,
            queryPrefix: spec.queryPrefix, docPrefix: spec.docPrefix,
            pooling: spec.pooling == .cls ? .cls : .mean, tokenizerHash: spec.tokenizerHash,
            windowWords: spec.windowWords, overlapDivisor: spec.overlapDivisor,
            maxSpans: spec.maxSpans, maxSequence: spec.maxSequence, isActive: true)
        testActiveEncoderModelRecord = { _ in row }
    }
}
