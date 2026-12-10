import Foundation
import Testing
import CorpusKit
import GeniusLocusKitTestSupport
@testable import GeniusLocusKit

@Suite struct LoadSpanEncoderTests {
    @Test func fatalMakerTurnsLaneOffAndReturnsNil() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let generation = await kit.derivedRebuildGenerations[handle]
        let result = await kit.loadSpanEncoder(for: handle, spec: .floor, unit: .cpu, step: "load", directory: nil, batch: 8, openGeneration: generation) { _, _ in throw EncoderError.deadlineExceeded("x") }
        #expect(result == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == "load deadline exceeded (x)")
    }

    @Test func nonFatalMakerLeavesLaneLiveAndReturnsNil() async throws {
        let kit = GeniusLocusKit()
        let handle = try await kit.openFakeEstate(spec: .floor)
        let generation = await kit.derivedRebuildGenerations[handle]
        let result = await kit.loadSpanEncoder(for: handle, spec: .floor, unit: .cpu, step: "load", directory: nil, batch: 8, openGeneration: generation) { _, _ in throw EncoderError.loadFailed("x") }
        #expect(result == nil)
        #expect(await kit.spanEncoderLaneDeadCause(for: handle) == nil)
    }

}
