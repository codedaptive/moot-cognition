// GeniusLocusKit+glkFingerprintsCaptured.swift
//
// Estate-surface forwarding for the two LocusKit temporal reads.
//
// GeniusLocusKit exposes fingerprintsCaptured and fingerprintBitSeries
// to callers (NeuronKit) who must reach the substrate only through the
// GLK estate surface (NeuronKit B-1). The underlying reads live on
// LocusKit.DrawerStore; this file and GeniusLocusKit+glkFingerprintBitSeries.swift bridge them through the estate
// surface using the same DrawerStore lazy-cache pattern as
// GeniusLocusKit+ensureDiaryStore.swift.
//
// Access pattern: GLK cannot reach `Estate.store` (internal to
// LocusKit). Instead it builds a DrawerStore lazily from
// `storages[handle]` and caches it in `fingerprintStores[handle]`
// so the schema-open cost is paid at most once per estate lifetime.

import Foundation
import LocusKit
import SubstrateTypes

public extension GeniusLocusKit {

    /// Returns the `Fingerprint256` of every non-tombstoned drawer captured
    /// within `window` for the given estate.
    ///
    /// Forwards to `DrawerStore.fingerprintsCaptured(in:)` on the estate's
    /// backing store. The returned array is in HLC-ascending order within
    /// the window and excludes any withdrawn (tombstoned) drawers.
    ///
    /// - Parameters:
    ///   - handle: Open estate handle.
    ///   - window: Closed date range; drawers captured outside this range
    ///     are excluded.
    /// - Returns: Fingerprints in HLC-ascending order within the window.
    /// - Throws: `.estateNotOpen` if the handle is not in the registry;
    ///   underlying storage errors on SQLite failure.
    func glkFingerprintsCaptured(
        in handle: EstateHandle,
        window: ClosedRange<Date>
    ) async throws -> [Fingerprint256] {
        let store = try await ensureFingerprintStore(for: handle)
        return try await store.fingerprintsCaptured(in: window)
    }
}
