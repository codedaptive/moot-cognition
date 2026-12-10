import CorpusKit
import GeniusLocusKitTestSupport
import Foundation
import PersistenceKit
import PersistenceKitInMemory
import SynapseKit
import Testing
@testable import GeniusLocusKit

@Suite struct SpanEncoderCensusTests {
    @Test func spanEncoderRegistrationMarksSpanEncode() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) != true)

        await kit.registerSpanEncoder(ScriptedSpanEncoder(), for: handle)

        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) == true)
    }

    @Test func spanRerankRegistrationDoesNotMarkSpanEncode() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        let encoder = SpanEncoderQuerySeam(encoder: ScriptedSpanEncoder())
        let reader = SynapseSpanVectorReader(store: try VectorStore.shared(for: storage))
        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) != true)

        await kit.registerSpanRerank(encoder, spanVectors: reader, for: handle)

        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) != true)
    }

    @Test func deadLaneEncoderRegistrationDoesNotMarkSpanEncode() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let generation = await kit.derivedRebuildGenerations[handle]
        await kit.turnSpanEncoderLaneOff(for: handle, openGeneration: generation, spec: .floor, cause: "dead")
        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) != true)

        await kit.registerSpanEncoder(ScriptedSpanEncoder(), for: handle)

        #expect(await kit.dutyCensusByHandle[handle]?.dirty.contains(.spanEncode) != true)
    }
}
