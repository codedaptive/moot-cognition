// EstateCatalog+remove.swift
//
// Removing a registered estate from the catalog.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// Remove a registered estate from the catalog and save. Never touches the
    /// estate's files. The active estate cannot be removed. A removed estate
    /// leaves the mounted list too.
    public mutating func remove(name: String) throws {
        guard let index = records.firstIndex(where: { $0.name == name }) else {
            throw EstateCatalogError.unknownName(name)
        }
        guard index != 0 else { throw EstateCatalogError.cannotRemoveActive(name) }
        records.remove(at: index)
        mountedNames.removeAll { $0 == name }
        try save()
    }
}
