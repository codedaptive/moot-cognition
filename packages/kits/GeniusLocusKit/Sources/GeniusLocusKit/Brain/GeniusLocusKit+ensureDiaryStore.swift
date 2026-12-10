import Foundation
import LocusKit

public extension GeniusLocusKit {
    /// Return the cached `DrawerStore` for `handle`, building one from the
    /// retained `Storage` on first use. Mirrors `ensureGrantSurface` in the
    /// grant surface plumbing (Verbs/GeniusLocusKit+GrantSurface.swift): the storage is retained
    /// in `storages[handle]` since `open`; the store is built lazily and
    /// cached in `diaryStores[handle]`. The diary reads and writes and
    /// `proposeSystemState` use it.
    internal func ensureDiaryStore(for handle: EstateHandle) async throws -> DrawerStore {
        if let store = diaryStores[handle] { return store }
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        let store = try await DrawerStore(storage: storage)
        await store.installFactDerivationAcceptanceSource(GLKFactDerivationAcceptanceSource(storage: storage))
        diaryStores[handle] = store
        return store
    }
}
