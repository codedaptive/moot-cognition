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
    /// `ensureDiaryStore(for:)` in `GeniusLocusKit+ensureDiaryStore.swift` and
    /// `ensureGrantSurface(for:)` here: the storage is retained in
    /// `storages[handle]` since `open`; the store is built lazily and cached
    /// in `kgStores[handle]`. Caching is required — `DrawerStore.init` applies
    /// schema migrations and reads the manifest on every instantiation.
    // Internal (not private): the Brain layer's meeting-decision filing
    // seam (GeniusLocusKit+captureMeetingDecisions.swift) writes KGFacts through the same
    // per-estate store this verb surface uses.
    internal func ensureKGStore(for handle: EstateHandle) async throws -> DrawerStore {
        if let store = kgStores[handle] { return store }
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        let store = try await DrawerStore(storage: storage)
        await store.installFactDerivationAcceptanceSource(GLKFactDerivationAcceptanceSource(storage: storage))
        kgStores[handle] = store
        return store
    }
}
