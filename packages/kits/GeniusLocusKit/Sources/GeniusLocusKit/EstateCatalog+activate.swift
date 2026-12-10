// EstateCatalog+activate.swift
//
// Making a registered estate the active one.
// Part of the estate catalog; the overview is in EstateCatalog.swift.

import Foundation
import MootProductIdentity
import OSLog
import Synchronization

extension EstateCatalog {

    /// Make a registered estate the active one, moving it to index zero, and
    /// save. The stored mounted list is unchanged: the new default is mounted
    /// because it is first, and the old default stays mounted only if the
    /// list names it.
    public mutating func activate(name: String) throws {
        guard let index = records.firstIndex(where: { $0.name == name }) else {
            throw EstateCatalogError.unknownName(name)
        }
        let record = records.remove(at: index)
        records.insert(record, at: 0)
        try save()
    }
}
