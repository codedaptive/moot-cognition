import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SynapseKit

// MARK: - GeniusLocusKit extension (standing signal entry point)

public extension GeniusLocusKit {

    /// One `spanEncode` cycle for `handle` (contract sheet §10): the
    /// registered encoder, the estate's VectorStore and the provisioned
    /// `encoder_batch`, resolved here so the resident supplies only the
    /// handle and the clock. No VectorStore registered → nothing to write
    /// → 0. Returns the units paid: drawers encoded, plus facts encoded and
    /// retired facts whose vectors were deleted (the fact batch). Leaves the
    /// duty census alone: `drainDuty`, which runs this batch, settles the
    /// span-encode count from what the batch paid.
    func runSpanEncodeBatch(handle: EstateHandle, now: Date) async throws -> Int {
        guard let store = vectorStores[handle] else { return 0 }
        // No encoder registered (the model was absent or failed to load when
        // the estate opened, or no active encoder is recorded): attempt
        // activation before walking the bit-27 debt, so a model that arrives
        // later is picked up on the next cycle. The retry reads the recorded
        // encoder_models row and never seeds one; with no active row the lane
        // stays off and the debt stays owed. A failed attempt is a clean
        // skip; the directory probe runs before any model load, so retrying
        // is free. A dead lane is registered (`DeadSpanEncoderLane`), so it
        // is never activated again in this open.
        if registeredSpanEncoder(for: handle) == nil {
            await activateSpanEncoderIfProvisioned(for: handle, seedIfAbsent: false)
        }
        let limit = await provisionedEncoderBatch(for: handle)
        // A bulk lane: the encoder on `encoder.bulk_compute_unit` (the recall
        // lane's own while the two units match), none while the lane is dead.
        // The overload below watches it.
        return try await runSpanEncodeBatch(
            handle: handle, encoder: await spanEncoder(for: handle, lane: .bulk),
            store: store, limit: limit, now: now)
    }

    /// One `spanEncode` cycle with the encoder and store supplied: the drawer
    /// batch, then the fact batch (`runFactVectorBatch`: the retired-fact
    /// sweep, then up to `limit` facts owed their two vectors). Called by
    /// `SpanEncodeSignal` on each REM-ALPHA (30 s) fire and by the
    /// handle-only cycle above.
    ///
    /// The supplied encoder is used watched (`watchedSpanEncoder`, for the
    /// open read on entry): a lane-fatal error from its encodings turns the
    /// estate's lane off, and the drawer batch and the fact batch stop on
    /// that error, their debt left owed. While the lane is dead no encoder is
    /// used: the cycle runs as with `encoder` nil, the retired-fact sweep
    /// still runs, and drawers and facts stay owed.
    ///
    /// - Parameters:
    ///   - handle:  the open estate.
    ///   - encoder: session's active `SpanEncoder` (nil when no encoder is
    ///     configured, or ignored while the lane is dead: no drawer or fact
    ///     is encoded, the retired-fact sweep still runs).
    ///   - store:   the estate's `VectorStore`.
    ///   - limit:   max drawers, and separately max facts, per batch (default
    ///     `SpanEncodeDuty.defaultBatchSize`).
    ///   - now:     deterministic clock.
    /// - Returns: the units paid across both batches.
    /// - Throws: `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    func runSpanEncodeBatch(
        handle: EstateHandle,
        encoder: (any SpanEncoder)?,
        store: VectorStore,
        limit: Int = SpanEncodeDuty.defaultBatchSize,
        now: Date
    ) async throws -> Int {
        // The open this cycle belongs to, read before the first await: the
        // watch turns off this open's lane only.
        let openGeneration = derivedRebuildGenerations[handle]
        let laneEncoder = spanEncoderLaneDeadCause(for: handle) == nil
            ? encoder.map { watchedSpanEncoder($0, for: handle, openGeneration: openGeneration) }
            : nil
        // The estate and queue checkpoints are deferred for the batch: its span
        // rows, bit-27 writes, centroid checkpoints and fact batch commit many
        // times, and the resident's span signal calls this without a duty job.
        return try await withDeferredDutyCheckpoints(handle) { [self] in
            try await spanEncodeBatchBody(handle: handle, encoder: laneEncoder, store: store, limit: limit, now: now)
        }
    }

    private func spanEncodeBatchBody(
        handle: EstateHandle,
        encoder: (any SpanEncoder)?,
        store: VectorStore,
        limit: Int,
        now: Date
    ) async throws -> Int {
        let estateObj = try estate(for: handle)
        let result = try await SpanEncodeDuty.encodeBatch(
            estate: estateObj, encoder: encoder, store: store, limit: limit, now: now)
        if !result.encodedSourceIDs.isEmpty {
            try await foldContainerCentroidSources(handle, sourceIDs: result.encodedSourceIDs, freshlyEncoded: true, now: now)
        }
        let facts = try await runFactVectorBatch(
            handle: handle, encoder: encoder, store: store, limit: limit, now: now)
        return result.encoded + facts.encoded + facts.reclaimed
    }
}
