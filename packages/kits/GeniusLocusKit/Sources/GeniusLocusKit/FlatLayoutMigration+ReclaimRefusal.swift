// Flat-layout → catalog-layout adoption: why a catalog estate could not be retired. The rationale and the
// retirement steps are in the header of FlatLayoutMigration.swift.

#if GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG

import Foundation
import LocusKit
import MootProductIdentity
import OSLog
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite

extension FlatLayoutMigration {

    // MARK: - The both-present case

    /// Why a catalog estate could not be retired in favour of the flat one.
    /// Every case is a refusal: the operator decides.
    public enum ReclaimRefusal: Sendable, Equatable, CustomStringConvertible {
        /// The catalog estate holds something the product did not seed.
        case userContent(String)
        /// The catalog estate could not be opened for the check.
        case unreadable(String)

        public var description: String {
            switch self {
            case .userContent(let what): return "the catalog estate holds \(what)"
            case .unreadable(let detail): return "the catalog estate could not be read: \(detail)"
            }
        }
    }
}

#endif
