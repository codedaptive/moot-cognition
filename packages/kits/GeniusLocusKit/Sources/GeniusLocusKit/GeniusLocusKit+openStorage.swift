// GeniusLocusKit+openStorage.swift — the storage of an estate open on this kit.

import Foundation
import LocusKit
import PersistenceKit

extension GeniusLocusKit {
    /// The storage of a handle in the registry. A handle not in the registry
    /// (closed, never opened on this kit, or mid-close: `close` drops the
    /// registry entry first and the storage last) throws
    /// `GeniusLocusKitError.estateNotOpen`.
    func openStorage(_ handle: EstateHandle) throws -> any Storage {
        _ = try estate(for: handle)
        // Not reached: `open` sets the registry entry and the storage together,
        // with no suspension between, and `close` drops the storage after the
        // registry entry, so a registered handle always has its storage. The
        // guard only unwraps it.
        guard let storage = storages[handle] else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        return storage
    }
}
