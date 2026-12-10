import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SubstrateTypes
import SynapseKit

extension GeniusLocusKit {
    /// The span-encode duty's fact batch, run after its drawer batch.
    ///
    /// First the retired-fact sweep: up to `limit` retired holders (bit 14
    /// set, in id order) have their rows deleted (`reclaimRetiredFactVectors`),
    /// which needs no encoder. Then, when `encoder` is non-nil, up to `limit`
    /// active facts owed their vectors (bit 14 clear, in id order) are
    /// encoded and written (`encodeFactVectors`).
    ///
    /// Each read runs after its own per-estate cursor: the holders after
    /// `retiredFactSweepCursors`, the owed facts after `factVectorCursors`.
    /// The sweep cursor then moves to the last holder read; the fact cursor
    /// moves to the last fact attempted (`encodeFactVectors`), failures
    /// included, and stays where it was when the batch was cancelled before
    /// its first fact, so a cancelled batch skips no fact it never tried. A
    /// holder whose delete keeps failing, or a fact whose encode keeps
    /// failing, therefore stays in its set but is passed over until the
    /// cursor wraps: when the read after the cursor comes back short of
    /// `limit`, the end of the set was reached and the next batch starts at
    /// the lowest id again; when it comes back empty, this batch starts
    /// there at once. Nothing is skipped for good.
    ///
    /// The batch is fenced to the open it started in. It reads the estate's
    /// span generation (`derivedRebuildGenerations`, fresh per `open`,
    /// dropped by `close`) and resolves the estate once, on entry, before
    /// any await. Each cursor write is made only while that generation is
    /// unchanged, the sweep's wrap-around read and the encode each start
    /// only then, and inside the encode (`encodeFactVectors`) so is each of
    /// the three writes per fact: the row write, the bit 14 write, and the
    /// reclaim that follows them (`reclaimIfRetiredAfterWrite`). The owed-fact
    /// read and its wrap-around re-read go through the estate resolved on
    /// entry, never the handle, so neither reads the reopened estate's debt;
    /// the re-read itself is not fenced, and needs no fence, because every
    /// write after it is. A close during the encode, reopen or not, therefore
    /// leaves no cursor for the next open, and the batch writes no row, no
    /// bit 14 and runs no reclaim after it: facts it did not write stay owed
    /// for the reopened estate's own duty.
    ///
    /// The sweep itself is not fenced. A close during it leaves no sweep
    /// cursor and starts no encode, but the holders on that sweep page go
    /// on through the handle (`deleteFactVectors`), and close suspends
    /// between clearing the estate registry and the encoder lanes. So a
    /// holder may end up with its rows deleted or kept, and its bit 14
    /// cleared or still set. Every interleaving of close and reopen with the
    /// sweep is harmless. A holder's rows are only ever deleted because the
    /// fact is retired. `deleteFactVectors` clears bit 14 only after deleting
    /// rows under every lane the estate's encoder registry or the registered
    /// encoder names, and it throws, leaving the bit set, when that registry
    /// cannot be read or no lane is named: a close that has dropped the
    /// estate's storage makes the lane read throw. So no holder loses its
    /// bit while it keeps rows under a lane the registry or the registered
    /// encoder names. Rows written under a model that neither names are
    /// outside every lane read and are not covered: the delete neither
    /// removes them nor keeps the bit for them. A holder left with bit 14 set is retried by
    /// the next open's sweep, which deletes whatever rows remain and clears
    /// the bit.
    func runFactVectorBatch(
        handle: EstateHandle,
        encoder: (any SpanEncoder)?,
        store: VectorStore,
        limit: Int,
        now: Date
    ) async throws -> FactVectorBatchResult {
        // Both read before the first await: the open this batch belongs to.
        let openGeneration = derivedRebuildGenerations[handle]
        let estate = try estate(for: handle)
        let sweepCursor = retiredFactSweepCursors[handle]
        var sweep = try await reclaimRetiredFactVectors(
            handle, store: store, limit: limit, afterFactID: sweepCursor)
        if sweep.read == 0, sweepCursor != nil, isSameOpen(handle, openGeneration) {
            sweep = try await reclaimRetiredFactVectors(handle, store: store, limit: limit, afterFactID: nil)
        }
        if isSameOpen(handle, openGeneration) {
            retiredFactSweepCursors[handle] = sweep.read < limit ? nil : sweep.lastID
        }
        // A close during the sweep ends the batch here: the handle may now
        // name a reopened estate whose debt is not this open's to pay.
        guard let encoder, isSameOpen(handle, openGeneration) else {
            return FactVectorBatchResult(encoded: 0, reclaimed: sweep.reclaimed, failed: sweep.failed)
        }
        let cursor = factVectorCursors[handle]
        var pending = try await estate.factVectorDebtBatch(limit: limit, afterFactID: cursor)
        if pending.isEmpty, cursor != nil {
            pending = try await estate.factVectorDebtBatch(limit: limit)
        }
        let paid = try await encodeFactVectors(
            handle, estate: estate, facts: pending, encoder: encoder, store: store, now: now,
            openGeneration: openGeneration)
        // A close during the encode leaves the cursor unwritten: it belongs
        // to that open, not to whichever open holds the handle now.
        if isSameOpen(handle, openGeneration) {
            if pending.isEmpty {
                factVectorCursors[handle] = nil
            } else if let attempted = paid.lastAttemptedID {
                // Past the last fact attempted, never past one a cancelled
                // batch left unattempted; a short read attempted to its end
                // wraps.
                let wrapped = attempted == pending.last?.id && pending.count < limit
                factVectorCursors[handle] = wrapped ? nil : attempted
            }
        }
        return FactVectorBatchResult(
            encoded: paid.encoded, reclaimed: sweep.reclaimed, failed: sweep.failed + paid.failed)
    }
}
