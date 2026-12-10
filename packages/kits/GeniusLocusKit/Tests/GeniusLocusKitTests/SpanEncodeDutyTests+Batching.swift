// SpanEncodeDutyTests+Batching.swift
// SpanEncodeDutyTests: batch encoding, batch publication and the fake-encoder pump (suite declared in SpanEncodeDutyTests.swift).

import Testing
import Foundation
import CorpusKit
import SynapseKit
@testable import GeniusLocusKit

extension SpanEncodeDutyTests {
    @Test("ADR-028 E1: one encoder call covers every pending drawer in the batch")
    func batchEncodesWithOneEncoderCall() async throws {
        let context = FakeContext(items: fiveItems())
        let writer = FakeWriter()
        let encoder = CountingEncoder()

        let result = try await SpanEncodeDuty._encodeBatch(
            context: context, encoder: encoder, writer: writer, limit: 64, now: t0)

        #expect(result.encoded == 5)
        #expect(result.failed == 0)
        #expect(encoder.calls == 1, "the batch is one round trip through the encoder")
        #expect(await writer.callCount() == 5, "the vectors are dealt back to every drawer")
    }

    @Test("ADR-028 E1: a failed batch falls back per drawer and only the bad drawer fails")
    func batchFailureFallsBackPerDrawer() async throws {
        var items = fiveItems()
        items[2] = (id: "drawer-2", content: "this drawer holds poison words for the encoder")
        let context = FakeContext(items: items)
        let writer = FakeWriter()
        let encoder = CountingEncoder()

        let result = try await SpanEncodeDuty._encodeBatch(
            context: context, encoder: encoder, writer: writer, limit: 64, now: t0)

        #expect(result.encoded == 4, "the four clean drawers are encoded on their own")
        #expect(result.failed == 1, "the poisoned drawer alone fails")
        #expect(encoder.calls == 6, "one batch call, then one call per drawer")
        #expect(await context.isIndexed("drawer-2") == false, "bit 27 stays clear for retry")
        #expect(await writer.spanCount(for: "drawer-2") == 0)
        #expect(await writer.callCount() == 4)
    }

    // MARK: - Test 1: pump with fake encoder sets bit 27 and writes spans

    @Test("a batch is one publication: begin before the first write, end after the last")
    func batchIsOnePublication() async throws {
        let context = FakeContext(items: fiveItems())
        let writer = FakeWriter()
        let result = try await SpanEncodeDuty._encodeBatch(
            context: context, encoder: FakeEncoder(windowWords: 3, maxSpans: 4), writer: writer, limit: 64, now: t0)
        #expect(result.encoded == 5)
        let events = await writer.events
        #expect(events == ["begin"] + Array(repeating: "write", count: 5) + ["end"])
    }

    @Test("pump with fake encoder: 5 drawers encoded, bit 27 set, span rows written")
    func pumpWithFakeEncoderSetsBitAndWritesSpans() async throws {
        let items = fiveItems()
        let context = FakeContext(items: items)
        let writer = FakeWriter()
        let encoder = FakeEncoder(windowWords: 3, maxSpans: 4)

        // One pump: all five items are pending (bit 27 clear).
        let result = try await SpanEncodeDuty._encodeBatch(
            context: context,
            encoder: encoder,
            writer: writer,
            limit: 64,
            now: t0)

        // Contract: all five encoded, zero skipped, zero failed.
        #expect(result.encoded == 5,
            "all 5 drawers must be encoded in one pump")
        #expect(result.skipped == 0, "no empty-content drawers → zero skipped")
        #expect(result.failed == 0, "fake encoder never throws → zero failed")

        #expect(result.encodedSourceIDs == items.map(\.id))
        // Bit 27 must be set on all five drawers.
        for i in 0..<5 {
            let id = "drawer-\(i)"
            let indexed = await context.isIndexed(id)
            #expect(indexed, "drawer \(id) must have bit 27 set after encoding")
        }

        // Span rows must have been written (call count = 5, one per drawer).
        let callCount = await writer.callCount()
        #expect(callCount == 5, "writer must have been called once per drawer")

        // Verify span count ≥ 1 for a non-empty drawer (Spanner.spans governs exact count).
        let spanCount = await writer.spanCount(for: "drawer-0")
        #expect(spanCount >= 1, "at least one span must be written for a non-empty drawer")

        // Second pump: all bits set, nothing pending.
        // Failure mode: a drawer encoded twice would have bit 27 set from the
        // first pump, so pending returns zero — result2 must be all-zero.
        let result2 = try await SpanEncodeDuty._encodeBatch(
            context: context,
            encoder: encoder,
            writer: writer,
            limit: 64,
            now: t0)
        #expect(result2.encoded == 0,
            "second pump must encode 0 (all bits already set)")
    }
}
