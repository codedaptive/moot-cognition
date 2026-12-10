import Foundation
import LocusKit
import SubstrateTypes

extension GeniusLocusKit {

    /// Returns the cached fingerprint `DrawerStore` for `handle`, creating
    /// it on first access.
    ///
    /// Mirrors `ensureDiaryStore(for:)` in `GeniusLocusKit+ensureDiaryStore.swift`: the store
    /// is built from `storages[handle]` rather than `Estate.store` (which is
    /// `internal` to LocusKit). The fingerprint store is read-only from GLK's
    /// perspective — it is never used for writes.
    func ensureFingerprintStore(for handle: EstateHandle) async throws -> DrawerStore {
        if let store = fingerprintStores[handle] { return store }
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        let store = try await DrawerStore(storage: storage)
        await store.installFactDerivationAcceptanceSource(GLKFactDerivationAcceptanceSource(storage: storage))
        fingerprintStores[handle] = store
        return store
    }
}
