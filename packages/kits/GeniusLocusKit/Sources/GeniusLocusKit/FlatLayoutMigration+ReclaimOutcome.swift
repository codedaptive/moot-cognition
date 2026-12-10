// Flat-layout → catalog-layout adoption: what reclaimDefaultSlot did. The rationale and the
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

    /// What `reclaimDefaultSlot` did.
    public enum ReclaimOutcome: Sendable, Equatable {
        /// `run` had nothing to do, or only one layout held a database and
        /// the plain move ran; carries that move's outcome.
        case moved(Outcome)
        /// The catalog estate held only the product's seeded charters; its
        /// files and Keychain key were retired and the flat estate moved in.
        case reclaimed(retired: [String], moved: [String])
        /// Both layouts hold a database and the catalog estate is not
        /// provably free of user content. Nothing touched.
        case refused(flat: URL, catalog: URL, reason: ReclaimRefusal)
    }
}

#endif
