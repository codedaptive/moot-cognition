// Flat-layout → catalog-layout adoption: what the read-only proof concluded. The rationale and the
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

    /// What the read-only proof concluded about a catalog candidate.
    ///
    /// A refusal identifies user content or why the candidate could not be
    /// read; only `.seededOnly` permits `reclaimDefaultSlot` to retire it.
    public enum CandidateProof: Sendable, Equatable {
        /// Every checked item belongs to the product's seeded charter set.
        case seededOnly
        /// User content was found, or the candidate could not be read.
        case refused(ReclaimRefusal)
    }
}

#endif
