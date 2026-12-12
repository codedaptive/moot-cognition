import Foundation
import LocusKit
import SubstrateTypes

extension GeniusLocusKit {

    /// Returns the cached fingerprint `DrawerStore` for `handle`, creating
    /// it on first access.
    ///
    /// Mirrors `ensureDiaryStore(for:now:)` in `GeniusLocusKit+ensureDiaryStore.swift`: the store
    /// is built from `storages[handle]` rather than `Estate.store` (which is
    /// `internal` to LocusKit). The fingerprint store is read-only from GLK's
    /// perspective — it is never used for writes.
    func ensureFingerprintStore(for handle: EstateHandle, now: Date) async throws -> DrawerStore {
        if let store = fingerprintStores[handle] { return store }
        let storage = try openStorage(handle)
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let store = try await DrawerStore(storage: storage, now: now)
        await store.installFactDerivationAcceptanceSource(GLKFactDerivationAcceptanceSource(storage: storage))
        // A close, or a close and reopen, during the build: the store holds
        // the closed open's storage and is not cached.
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        fingerprintStores[handle] = store
        return store
    }
}
