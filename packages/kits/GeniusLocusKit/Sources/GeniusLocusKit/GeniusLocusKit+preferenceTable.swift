// GeniusLocusKit+preferenceTable.swift — GeniusLocusKit
//
// The preferences table of an open estate (the table: EstatePreferenceTable.swift).

import Foundation
import PersistenceKit
import SubstrateTypes

public extension GeniusLocusKit {
    /// The preferences table of the estate `handle` names.
    ///
    /// - Throws: `GeniusLocusKitError.estateNotOpen` for a stale handle.
    func preferenceTable(for handle: EstateHandle) throws -> EstatePreferenceTable {
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        return EstatePreferenceTable(storage: storage, estateID: handle.estateUUID)
    }
}
