import Foundation
import os
import CorpusKit
import MootProductIdentity
import LocusKit
import QueueKit

public extension GeniusLocusKit {

    /// All non-tombstoned drawers in the addressed estate.
    ///
    /// The dreaming daemon's co-occurrence builder calls this to derive
    /// latent candidate pairs from the drawer graph. This is the same
    /// estate-wide walk `GLK.feedAuditLog` and the audit-log recovery use;
    /// the dreaming adapter is a second consumer. Delegates to
    /// `Estate.allDrawers()`.
    ///
    /// - Throws: `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    func allDrawers(in handle: EstateHandle) async throws -> [Drawer] {
        let estate = try estate(for: handle)
        return try await estate.allDrawers()
    }

    /// Up to `limit` drawers in the addressed estate (including tombstoned
    /// rows), in `(eventTime, content, id)` ascending order, fully hydrated.
    ///
    /// The bounded counterpart to `allDrawers(in:)`. The maintenance reader
    /// uses this so the health scan reads O(min(N_estate, limit)) rows at the
    /// storage tier rather than pulling the full corpus and truncating in
    /// process. Passing `nil` reads the full corpus, identical to
    /// `allDrawers(in:)`. Delegates to `Estate.allDrawers(limit:)`.
    ///
    /// B-10a: internal read — no `traceLimit` is set, so no recall-trace rows
    /// are written.
    ///
    /// - Throws: `GeniusLocusKitError.estateQuiesced` if the estate is quiesced
    ///   or draining (no recall-generation bump);
    ///   `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    func allDrawers(in handle: EstateHandle, limit: Int?) async throws -> [Drawer] {
        try requireMountedForRead(handle)
        let estate = try estate(for: handle)
        return try await estate.allDrawers(limit: limit)
    }
}
