// EstateCatalog+rename.swift
//
// Renaming a registered estate.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// Rename a registered estate and save. Its directory does not change. A
    /// mounted estate stays mounted under its new name, in the same place in
    /// the mounted list.
    public mutating func rename(_ name: String, to newName: String) throws {
        guard Self.isValidName(newName) else { throw EstateCatalogError.invalidName(newName) }
        guard let index = records.firstIndex(where: { $0.name == name }) else {
            throw EstateCatalogError.unknownName(name)
        }
        guard newName == name || record(named: newName) == nil else {
            throw EstateCatalogError.duplicateName(newName)
        }
        records[index] = EstateRecord(name: newName, directory: records[index].directory,
                                      backend: records[index].backend)
        mountedNames = mountedNames.map { $0 == name ? newName : $0 }
        try save()
    }
}
