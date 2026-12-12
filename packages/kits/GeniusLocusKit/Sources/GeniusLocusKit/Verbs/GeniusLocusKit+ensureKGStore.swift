import Foundation
import MootProductIdentity
import IntellectusLib
import OSLog
import CryptoKit
import CorpusKit
import EngramLib
import FactExtractionKit
import LocusKit
import PersistenceKit
import SynapseKit
import SubstrateTypes

public extension GeniusLocusKit {
    // MARK: - Internal helpers

    /// Return the cached `DrawerStore` for KGFact writes against `handle`,
    /// building one from the retained `Storage` on first use. Mirrors
    /// `ensureDiaryStore(for:now:)` in `GeniusLocusKit+ensureDiaryStore.swift` and
    /// `ensureGrantSurface(for:)`: the store is built lazily over the
    /// estate's retained storage (`openStorage`) and cached in
    /// `kgStores[handle]`. Caching is required — `DrawerStore.init` applies
    /// schema migrations and reads the manifest on every instantiation. A
    /// handle not in the estate registry, or closed (or closed and reopened)
    /// while the store is built, throws `GeniusLocusKitError.estateNotOpen`
    /// and caches nothing.
    /// `now` is used only when the store is first built: it seeds the estate
    /// clock when the store is first built; each later write stamps with its own
    /// instant. A cached store ignores it.
    // Internal (not private): the Brain layer's meeting-decision filing
    // seam (GeniusLocusKit+captureMeetingDecisions.swift) writes KGFacts through the same
    // per-estate store this verb surface uses.
    internal func ensureKGStore(for handle: EstateHandle, now: Date) async throws -> DrawerStore {
        if let store = kgStores[handle] { return store }
        let storage = try openStorage(handle)
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        let store = try await DrawerStore(storage: storage, now: now)
        await store.installFactDerivationAcceptanceSource(GLKFactDerivationAcceptanceSource(storage: storage))
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        kgStores[handle] = store
        return store
    }
}
