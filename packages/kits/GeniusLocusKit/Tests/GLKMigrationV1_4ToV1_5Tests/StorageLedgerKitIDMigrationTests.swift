#if GLK_MIGRATION_V1_4_TO_V1_5

// StorageLedgerKitIDMigrationTests.swift
//
// Verifies that GLKMigrationCatalog.prepare runs the 1.4→1.5 capsule, which
// moves the vector tier's schema-version ledger rows from their VectorKit ids
// to their SynapseKit ids (same version, nothing else touched) and stamps the
// estate format v1_5; the chain then continues to the current format.
//
// Tests:
//   1. v1_4-stamped estate carrying the two old rows: after prepare the rows
//      carry the new ids at the same versions, the old ids have no row, a
//      bystander row is untouched, and the estate is stamped current.
//   2. Idempotence: a second prepare is a no-op; running the capsule directly
//      again reports `.noRow` for both pairs and writes its own v1_5 stamp.
//   3. An estate with no vector rows: the capsule reports `.noRow` for both
//      pairs, creates nothing, and stamps v1_5.
//   4. Rows under both ids: both are left as they are and reported as
//      `.conflict`; the stamp still advances.
//   5. Unstamped estate (nil stamp): prepare refuses it (`migrationRequired`),
//      leaves it unstamped, runs no capsule and creates no row under either id.
//   6. v1_0-stamped estate carrying the old rows: the full chain ends at
//      the current format (the rewrite runs before the 1.0→1.1 capsule,
//      which opens the vector store).
//   7. The capsule's pairs read the SynapseKit kitID/formerKitIDs constants, and the new ids are what
//      the vector tier's stores declare, so a migrated ledger is the ledger
//      those stores look their version up in.
//   8. On a SQLite estate a pre-rename runtime left behind, the renamed
//      store's ladder finds its row after the capsule and nothing runs;
//      without the capsule the ladder replays from version 0: v5→v6
//      rebuilds `vectors` and folds every row's generation to 0, and the
//      ledger keeps a duplicate row under the old id (the failure, observed).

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

// Tests 1-3 are here; 4-7 are in StorageLedgerKitIDMigrationTests+EdgeCases.swift, 8 in
// StorageLedgerKitIDMigrationTests+SQLiteReplay.swift, and the estate helpers in the Support file.

@Suite("StorageLedgerKitIDMigration", .serialized)
struct StorageLedgerKitIDMigrationTests {

    // MARK: §1 Core: the rows move, nothing else changes, v1_5 stamped

    @Test
    func v1_4EstateRowsMoveToTheirNewIds() async throws {
        let (kit, handle, storage) = try await makeEstate(stampedAt: .v1_4)
        try await seedLedger(storage, kitID: "Bystander", version: 9)
        let locusBefore = try await version(storage, "LocusKit")
        #expect(try await version(storage, pairs.vectorStore.from) == 6)
        #expect(try await version(storage, pairs.representationClaims.from) == 1)
        #expect(try await version(storage, pairs.vectorStore.to) == 0)

        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        // The chain continues past this capsule to the current format.
        #expect(prep.format == .current)
        // Every historical chain ends in the 1.15 -> 1.16 derivation quality rank capsule,
        // which reports the preparation as migrated.
        #expect(prep.migrated == true)
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .current)

        // The row moves under its new id and the v7 capsule the same prepare
        // runs lifts it to the declared version, so the moved row reads current.
        #expect(try await version(storage, pairs.vectorStore.to) == VectorStore.schemaDeclaration.version)
        #expect(try await version(storage, pairs.representationClaims.to) == 1)
        #expect(try await version(storage, pairs.vectorStore.from) == 0)
        #expect(try await version(storage, pairs.representationClaims.from) == 0)
        #expect(try await version(storage, "Bystander") == 9)
        #expect(try await version(storage, "LocusKit") == locusBefore)
    }

    // MARK: §2 Idempotence

    @Test
    func prepareTwiceIsNoOpAndDirectRerunReportsNoRow() async throws {
        let (kit, handle, storage) = try await makeEstate(stampedAt: .v1_4)
        let first = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(first.format == .current)
        let second = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(second.format == .current)
        #expect(second.migrated == false)

        // The capsule on its own: no rows to move, and its own stamp (v1_5)
        // is what it writes, whatever the chain wrote after it.
        let report = try await kit.runStorageLedgerKitIDMigration(handle: handle, now: testNow)
        #expect(report == StorageLedgerKitIDMigrationReport(vectorStore: .noRow, representationClaims: .noRow))
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .v1_5)
        #expect(try await version(storage, pairs.vectorStore.to) == VectorStore.schemaDeclaration.version)
        #expect(try await version(storage, pairs.representationClaims.to) == 1)
    }

    // MARK: §3 No vector rows: nothing created, still stamped

    @Test
    func estateWithoutVectorRowsIsStampedWithoutChange() async throws {
        let (kit, handle, storage) = try await makeEstate(stampedAt: .v1_4, withOldRows: false)
        let report = try await kit.runStorageLedgerKitIDMigration(handle: handle, now: testNow)
        #expect(report == StorageLedgerKitIDMigrationReport(vectorStore: .noRow, representationClaims: .noRow))
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .v1_5)
        #expect(try await version(storage, pairs.vectorStore.to) == 0)
        #expect(try await version(storage, pairs.vectorStore.from) == 0)
        #expect(try await version(storage, pairs.representationClaims.to) == 0)
        #expect(try await version(storage, pairs.representationClaims.from) == 0)
    }

}

#endif // GLK_MIGRATION_V1_4_TO_V1_5
