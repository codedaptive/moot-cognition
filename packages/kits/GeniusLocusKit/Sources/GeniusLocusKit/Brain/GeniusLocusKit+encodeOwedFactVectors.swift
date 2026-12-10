import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SubstrateTypes
import SynapseKit

extension GeniusLocusKit {
    /// Pay every owed fact now: the reindex pass (`reindexMissing`). Walks
    /// the retired holders once in id order, `encoder_batch` per page,
    /// deleting their rows, then walks the whole fact debt once in id order,
    /// `encoder_batch` facts per encoder call. Each walk resumes after the
    /// last id of each page, so a holder whose delete fails or a fact whose
    /// encode fails does not hold back the ones behind it (it stays in its
    /// set for the duty). Loads the
    /// span encoder when the estate is provisioned for one and none is
    /// registered yet, as the duty does: from the recorded active
    /// encoder_models row only, never seeding one. No vector store, or no
    /// encoder after that attempt (including an estate with no active
    /// encoder recorded, whose lane is off, and an estate whose lane is
    /// dead for this open, which is never activated again): returns 0 and
    /// the facts stay owed. The encoder is watched: a lane-fatal encode error
    /// turns the lane off, the pass reads no further page once the lane is
    /// dead, and the facts it did not pay stay owed.
    ///
    /// Fact rows, like drawer span rows, are written at the model's serving
    /// generation (`writeSpanVectors`); no shadow generation is involved.
    ///
    /// Called by `reindexMissing`, by the early exits of
    /// `reindexMissingDeferred` (through the detached pass
    /// `payOwedFactVectorsDetached` keeps a handle on), and at the end of the
    /// palace import (VaultKit `PalaceBridge`), so every import tail ends
    /// with it. Each page that wrote vectors marks the `spanEncode` duty's
    /// census dirty (`payOwedFactVectorPages`). Checks for cancellation
    /// before each page and throws `CancellationError` when cancelled.
    ///
    /// A handle not in the registry (closed, never opened on this kit, or
    /// mid-close) throws `GeniusLocusKitError.estateNotOpen` before anything
    /// is read, loaded or written.
    ///
    /// - Returns: the number of facts whose vectors were written.
    public func encodeOwedFactVectors(_ handle: EstateHandle, now: Date) async throws -> Int {
        _ = try estate(for: handle)
        guard let store = vectorStores[handle] else { return 0 }
        // The open this pass belongs to, read before the first await.
        let openGeneration = derivedRebuildGenerations[handle]
        if registeredSpanEncoder(for: handle) == nil {
            await activateSpanEncoderIfProvisioned(for: handle, seedIfAbsent: false)
        }
        let limit = await provisionedEncoderBatch(for: handle)
        var sweepCursor: String? = nil
        while true {
            // A cancelled pass (the detached import-tail pass on estate
            // close) stops between pages; what it did not reach stays in
            // its set for the duty.
            try Task.checkCancellation()
            let sweep = try await reclaimRetiredFactVectors(
                handle, store: store, limit: limit, afterFactID: sweepCursor)
            guard let last = sweep.lastID else { break }
            sweepCursor = last
        }
        // A bulk lane: the encoder on `encoder.bulk_compute_unit` (the recall
        // lane's own while the two units match); none while the lane is dead.
        // The bulk lanes' own encoder comes watched; the recall lane's may
        // have been registered raw (`registerSpanEncoder`), so it is watched
        // here, a no-op on one already watched.
        guard let bulk = await spanEncoder(for: handle, lane: .bulk) else { return 0 }
        let encoder = watchedSpanEncoder(bulk, for: handle, openGeneration: openGeneration)
        // However the pass ends (done, a failed page, cancellation), the bulk
        // lanes' own span encoder (held only when the two compute units
        // differ) is not kept idle; a pass that outlived its open (close then
        // reopen of the same handle) leaves the new open's encoder alone.
        defer { if isSameOpen(handle, openGeneration) { releaseBulkSpanEncoder(for: handle) } }
        return try await payOwedFactVectorPages(
            handle, estate: try estate(for: handle), encoder: encoder, store: store, limit: limit, now: now)
    }
}
