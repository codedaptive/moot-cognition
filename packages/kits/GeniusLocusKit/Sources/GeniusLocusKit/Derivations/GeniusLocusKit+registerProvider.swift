import Foundation
import FactExtractionKit
import LatticeLib
import QueueKit
import SubstrateTypes
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    func registerProvider(_ registration: ProviderRegistration, for handle: EstateHandle, now: Int64) async throws {
        guard let storage = storages[handle] else { throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID) }
        try await PreferredWorkerStore(storage: storage).register(registration, now: now,
            policy: preferredWorkerConfigurations[handle]?.policy ?? .init())
    }
}
