#if GLK_MIGRATION_V1_5_TO_V1_6

// IndexCompositionColumnDropMigrationTests.swift
//
// Verifies that GLKMigrationCatalog.prepare runs the 1.5→1.6 capsule, which
// drops the retired `corpus_index_state.composition_policy` column from a
// populated estate by replaying CorpusKit's checkpoint ladder (v4), keeps
// every checkpoint row, and stamps the estate format v1_6.
//
// Tests:
//   1. v1_5-stamped estate whose ledger records CorpusKitIndexState at v3 and
//      whose checkpoint row carries the column: after prepare the column is
//      gone, the row's other fields are intact, the ledger reads v4 and the
//      estate is stamped current (the chain continues through the 1.6→1.7
//      and 1.7→1.8 capsules after this one stamps v1_6).
//   2. The same on an estate with NO CorpusKitIndexState ledger row (the
//      composite-declaration shape every provisioned estate has): the ladder
//      replays from version 0 and still drops the column.
//   3. Idempotence: a second prepare is a no-op; running the capsule directly
//      again leaves the ledger at v4 and the stamp at v1_6.
//   4. Unstamped estate (nil stamp): prepare refuses it (`migrationRequired`),
//      leaves it unstamped, runs no capsule and records no CorpusKitIndexState row.
//   5. On a SQLite estate the column is physically gone (a row read returns
//      no such key) and the row survives.
//   6. v1_4-stamped estate: the chain runs the 1.4→1.5 capsule, this one,
//      the 1.6→1.7 capsule and the 1.7→1.8 capsule, ending at current (gated
//      on the 1.4→1.5 capsule being compiled).

import CorpusKit
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import Testing
import GeniusLocusKitMigrations

@testable import GeniusLocusKit
@testable import GLKMigrationV1_5ToV1_6

// Tests 1-3 are here; 4-6 are in IndexCompositionColumnDropMigrationTests+UnstampedAndChain.swift, and
// the legacy checkpoint and estate helpers in the Support file.

@Suite("IndexCompositionColumnDropMigration", .serialized)
struct IndexCompositionColumnDropMigrationTests {

    // MARK: §1 Ledger at v3: the column goes, the row stays, current stamped

    @Test
    func v1_5EstateWithLedgerRowDropsTheColumn() async throws {
        let storage = inMemory()
        let (kit, handle) = try await makeEstate(storage: storage, stampedAt: .v1_5)
        #expect(try await storage.currentSchemaVersion(for: checkpointKitID) == 3)
        #expect(try await checkpointRow(storage)["composition_policy"] == .text("lex=original;dense=original"))

        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(prep.format == .current)
        // Every historical chain ends in the 1.15 -> 1.16 derivation quality rank capsule,
        // which reports the preparation as migrated.
        #expect(prep.migrated == true)
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .current)
        #expect(try await storage.currentSchemaVersion(for: checkpointKitID)
            == CorpusIndexStateStore.schemaDeclaration.version)

        let row = try await checkpointRow(storage)
        #expect(row["composition_policy"] == nil)
        #expect(row["content_id"] == .text("content-1"))
        #expect(row["revision"] == .int(2))
        #expect(row["digest"] == .text("digest-1"))
        #expect(row["index_version"] == .int(7))
        #expect(row["operational_bitmap"] == .bitmap(2))
    }

    // MARK: §2 No ledger row (composite shape): the ladder replays from 0

    @Test
    func v1_5EstateWithoutLedgerRowDropsTheColumn() async throws {
        let storage = inMemory()
        let (kit, handle) = try await makeEstate(storage: storage, stampedAt: .v1_5, withLedgerRow: false)
        #expect(try await storage.currentSchemaVersion(for: checkpointKitID) == 0)

        let report = try await kit.runIndexCompositionColumnDropMigration(handle: handle, now: testNow)
        #expect(report == IndexCompositionColumnDropMigrationReport(
            checkpointSchemaVersion: CorpusIndexStateStore.schemaDeclaration.version, format: .v1_6))
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .v1_6)
        let row = try await checkpointRow(storage)
        #expect(row["composition_policy"] == nil)
        #expect(row["content_id"] == .text("content-1"))
        #expect(row["operational_bitmap"] == .bitmap(2))
    }

    // MARK: §3 Idempotence

    @Test
    func prepareTwiceIsNoOpAndDirectRerunLeavesTheLadderAlone() async throws {
        let storage = inMemory()
        let (kit, handle) = try await makeEstate(storage: storage, stampedAt: .v1_5)
        let first = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(first.format == .current)
        let second = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(second.format == .current)
        #expect(second.migrated == false)

        let report = try await kit.runIndexCompositionColumnDropMigration(handle: handle, now: testNow)
        #expect(report.checkpointSchemaVersion == CorpusIndexStateStore.schemaDeclaration.version)
        #expect(report.format == .v1_6)
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .v1_6)
        let row = try await checkpointRow(storage)
        #expect(row["composition_policy"] == nil)
        #expect(row["content_id"] == .text("content-1"))
    }

}

#endif // GLK_MIGRATION_V1_5_TO_V1_6
