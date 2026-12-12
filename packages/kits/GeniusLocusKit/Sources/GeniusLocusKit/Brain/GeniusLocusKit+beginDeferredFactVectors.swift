import Foundation
import MootProductIdentity
import CorpusKit
import LocusKit
import OSLog
import SubstrateKernel
import SubstrateTypes
import SynapseKit

extension GeniusLocusKit {
    /// Open a deferral of inline fact vectors for `handle`: until the matching
    /// `endDeferredFactVectors`, a filed fact is stored with its vector debt
    /// set (bit 14 clear) instead of being encoded alone. A bulk import files
    /// thousands of facts in a row, and one encoder call per fact runs the
    /// accelerator at batch size one. Deferrals nest. A handle not in the
    /// registry throws `estateNotOpen` before the deferral is opened.
    public func beginDeferredFactVectors(_ handle: EstateHandle) throws {
        _ = try estate(for: handle)
        factVectorDeferrals[handle, default: 0] += 1
    }

    /// Close a deferral. A handle not in the registry throws `estateNotOpen`
    /// before the deferral is read. The outermost close pays every fact owed its vectors,
    /// a page of `encoder_batch` facts per encoder call (`encodeFactVectors`,
    /// the fact-vector duty's own path), so the facts the deferral filed leave
    /// it vectored, bit 14 set, as inline filing left them. With no live
    /// recall-lane encoder (none registered, or the lane dead) or no vector
    /// store nothing is paid, as inline filing paid nothing. The encoder is
    /// watched: a lane-fatal encode error turns the lane off, no further page
    /// is read once the lane is dead, and the facts not paid stay owed. Each
    /// page that wrote vectors marks the `spanEncode` duty's census dirty
    /// before the next page is read, so a close that throws part way leaves
    /// the census dirty for the pages it wrote. A close, or a close and
    /// reopen, during a page throws `estateNotOpen` before that page's census
    /// mark. Returns the facts encoded.
    @discardableResult
    public func endDeferredFactVectors(_ handle: EstateHandle, now: Date) async throws -> Int {
        _ = try estate(for: handle)
        guard let depth = factVectorDeferrals[handle] else { return 0 }
        if depth > 1 { factVectorDeferrals[handle] = depth - 1; return 0 }
        factVectorDeferrals[handle] = nil
        // The open this pass belongs to, read before the first await.
        let openGeneration = derivedRebuildGenerations[handle]
        guard let store = vectorStores[handle],
              let live = await spanEncoder(for: handle, lane: .recall) else { return 0 }
        let encoder = watchedSpanEncoder(live, for: handle, openGeneration: openGeneration)
        let limit = await provisionedEncoderBatch(for: handle)
        // Read again after the awaits: a close can land between them.
        let estate = try estate(for: handle)
        var encoded = 0
        var cursor: String? = nil
        while true {
            if spanEncoderLaneDeadCause(for: handle) != nil { break }
            let page = try await estate.factVectorDebtBatch(limit: limit, afterFactID: cursor)
            guard let last = page.last else { break }
            cursor = last.id
            let written = try await encodeFactVectors(
                handle, estate: estate, facts: page, encoder: encoder, store: store, now: now,
                openGeneration: nil).encoded
            guard isStillOpen(handle, since: openGeneration) else {
                throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
            }
            if written > 0 { dutyBatchRan(.spanEncode, in: handle) }
            encoded += written
        }
        return encoded
    }
}
