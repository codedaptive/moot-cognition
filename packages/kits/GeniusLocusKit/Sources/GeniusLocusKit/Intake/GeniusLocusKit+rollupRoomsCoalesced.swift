import CorpusKit
import EideticLib
import Foundation
import MootProductIdentity
import LocusKit
import OSLog
import SubstrateML

public extension GeniusLocusKit {
    /// The encode rider's room rollup, coalesced across a burst of drain
    /// batches: a batch adds its containers (each with its latest `filedAt`;
    /// the latest batch's value wins) to the pending set, and the batch that
    /// room and wing once. A room root hashes every live drawer in the room,
    /// so rolling a growing room up after every batch cost the room's size per
    /// batch, quadratic over an import (sampled on a 1.17M-drawer import:
    /// most of the drain's time). The roots are the full recompute's; only
    /// the time they land moves, to the burst's last batch, still inside
    /// drain-completion accounting. A failed rollup stays pending for the
    /// next batch; a failed containers read is logged and adds nothing to
    /// pending.
    func rollupRoomsCoalesced(_ handle: EstateHandle, estate: Estate, drawerIDs: [String],
                              corpus: CorpusContentEngine) async {
        let batch: [UUID: Date]
        do {
            batch = try await estate.rollupContainers(forDrawers: drawerIDs)
        } catch {
            Self.intakeLog.warning("room rollup containers read failed: \(error, privacy: .public)")
            return
        }
        let wasPending = pendingRoomRollups[handle] != nil
        var pending = pendingRoomRollups[handle] ?? [:]
        pending.merge(batch) { _, latest in latest }
        // An unreadable depth rolls up now: never defer on a guess.
        if let depth = try? await corpus.ingestQueueDepth(), depth.pending > 0 {
            if !wasPending { try? await estate.setMeta(key: Self.roomRollupPendingMetaKey, value: "1") }
            pendingRoomRollups[handle] = pending
            return
        }
        do {
            try await estate.rollupContainers(pending)
            pendingRoomRollups[handle] = nil
            if wasPending { try? await estate.setMeta(key: Self.roomRollupPendingMetaKey, value: "0") }
        } catch {
            pendingRoomRollups[handle] = pending
            Self.intakeLog.warning("coalesced room rollup failed: \(error, privacy: .public)")
        }
    }
}
