#if GLK_MIGRATION_V1_4_TO_V1_5

import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import SynapseKit
import Testing
import GeniusLocusKitMigrations

@testable import GeniusLocusKit
@testable import GLKMigrationV1_4ToV1_5

// StorageLedgerKitIDMigrationTests: the renamed store opens a migrated SQLite estate without replaying
// its ladder; without the capsule it replays. The SQLite estate builder is in the Support file.

extension StorageLedgerKitIDMigrationTests {

    // MARK: §8 The renamed store opens the migrated estate without replaying

    /// The vector ladder is applied by `storage.migrate(to:
    /// VectorStore.schemaDeclaration)` at wire time. On a SQLite estate whose
    /// ledger still says `VectorKit`, that call finds no `SynapseKit` row and
    /// replays from version 0 against the v6 layout: the v5→v6 step rebuilds
    /// `vectors` through a copy table that resets every row's `generation`
    /// to 0 (a shadow-generation row is folded into the serving generation),
    /// and the ledger gains a duplicate row under the old id. After the
    /// capsule the row is found at v6 and nothing runs.
    @Test
    func renamedStoreOpensMigratedSQLiteEstateWithoutReplayingItsLadder() async throws {
        let migrated = try await sqliteVectorStateAfterWire(prepareFirst: true)
        #expect(migrated.rows == 1)
        #expect(migrated.generation == 3)
        #expect(migrated.newVersion == VectorStore.schemaDeclaration.version)
        #expect(migrated.oldVersion == 0)

        // Control: the same estate wired without the capsule replays. This
        // is the failure the capsule exists to prevent, observed.
        let replayed = try await sqliteVectorStateAfterWire(prepareFirst: false)
        #expect(replayed.rows == 1)
        #expect(replayed.generation == 0)
        #expect(replayed.newVersion == VectorStore.schemaDeclaration.version)
        #expect(replayed.oldVersion == VectorStore.schemaDeclaration.version)
    }
}

#endif // GLK_MIGRATION_V1_4_TO_V1_5
