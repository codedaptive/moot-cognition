import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SynapseKit

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

extension SpanEncodeDuty {
    // MARK: - Internal testable core

    /// Protocol-seam variant; tests inject mock context and writer.
    static func _encodeBatch(
        context: some SpanEncodeEstateContext,
        encoder: (any SpanEncoder)?,
        writer: some SpanVectorWriter,
        limit: Int,
        now: Date
    ) async throws -> SpanEncodeBatchResult {
        guard let encoder else {
            // Encoder nil: log once per call and return immediately. The signal
            // fires every 30 s; one log line per fire meets "log once per estate"
            // for the governor's duty-skipped diagnostic.
            log.warning("spanEncode: encoder is nil — duty skipped, all bits stay clear")
            return SpanEncodeBatchResult(encoded: 0, skipped: 0, failed: 0)
        }

        let pending = try await context.pendingSpanEncodeBatch(limit: limit)
        guard !pending.isEmpty else {
            return SpanEncodeBatchResult(encoded: 0, skipped: 0, failed: 0)
        }

        let spec = encoder.spec
        // A bulk lane: an encoder that asked for the Neural Engine and is on a
        // fallback tries the engine again before it runs (a no-op on the
        // engine, or for an encoder an operator put on the GPU or the CPU).
        await encoder.reattemptEngine()

        // ADR-028 E1: the encoder sees the batch once. Every drawer's spans
        // are planned first and their texts laid end to end in drawer order;
        // one `encodeSpans` call covers them all and the vectors are dealt
        // back to each drawer by its range. The vectors are exactly what one
        // call per drawer produces; only the number of round trips through
        // the model host changes.
        let planned = planSpanBatch(pending, spec: spec)
        var (plans, skipped) = (planned.plans, planned.skipped)
        let allTexts = planned.allTexts
        let batchVectors: [[Float]]?
        do {
            batchVectors = try await encodeSpanBatch(allTexts, encoder: encoder)
        } catch {
            // Only a lane-fatal error reaches here: every drawer stays owed.
            batchVectors = nil
            plans = []
        }

        // One publication for the batch: every span write below lands in the
        // store's deferred window and `endBatch` publishes once after them.
        // Nothing between the two throws (each step counts a drawer's failure
        // and goes on), so the publish is reached on every path.
        try await writer.beginBatch()
        let staged = await stageSpanWrites(
            plans, allTexts: allTexts, batchVectors: batchVectors, encoder: encoder, spec: spec)
        // The liveness recheck (`liveSpanWrites`, SECURITY) filters the staged
        // span sets immediately before the write.
        let live = await liveSpanWrites(staged.staged, context: context)
        let written = await writeSpanWrites(live.live, writer: writer)
        skipped += live.skipped
        var failed = staged.failed + live.failed + written.failed
        var encodedSourceIDs: [String] = []
        // Bit 27 (spanIndexed) only for drawers whose rows are written, through
        // the context's `Estate.setSpanIndexed`.
        for (item, spans) in written.written {
            do {
                try await context.setSpanIndexed(drawerID: item.id, indexed: true, now: now)
                encodedSourceIDs.append(item.id)
                log.debug("spanEncode: encoded drawer=\(item.id, privacy: .public) spans=\(spans, privacy: .public)")
            } catch {
                failed += 1
                log.warning("spanEncode: drawer=\(item.id, privacy: .public) error: \(error, privacy: .public)")
            }
        }

        try await writer.endBatch()

        return SpanEncodeBatchResult(
            encoded: encodedSourceIDs.count, skipped: skipped, failed: failed, encodedSourceIDs: encodedSourceIDs)
    }
}
