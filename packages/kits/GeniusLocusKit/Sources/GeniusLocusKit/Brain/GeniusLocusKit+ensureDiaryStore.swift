import Foundation
import LocusKit

public extension GeniusLocusKit {
    /// Return the cached `DrawerStore` for `handle`, building one from the
    /// retained `Storage` on first use. Mirrors `ensureGrantSurface` in the
    /// grant surface plumbing (Verbs/GeniusLocusKit+GrantSurface.swift): the storage is retained
    /// in `storages[handle]` since `open`; the store is built lazily and
    /// cached in `diaryStores[handle]`. The diary reads and writes and
    /// `proposeSystemState` use it.
    /// `now` is used only when the store is first built: it seeds the estate
    /// clock when the store is first built; each later write stamps with its own
    /// instant. A cached store ignores it.
    internal func ensureDiaryStore(for handle: EstateHandle, now: Date) async throws -> DrawerStore {
        if let store = diaryStores[handle] { return store }
        let storage = try openStorage(handle)
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let store = try await DrawerStore(storage: storage, now: now)
        await store.installFactDerivationAcceptanceSource(GLKFactDerivationAcceptanceSource(storage: storage))
        // A close, or a close and reopen, during the build: the store holds
        // the closed open's storage and is not cached.
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        diaryStores[handle] = store
        return store
    }
}
