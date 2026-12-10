#if GLK_MIGRATION_V1_6_TO_V1_7

// WholeRecordFloatVacuumMigrationTests.swift
//
// Verifies that GLKMigrationCatalog.prepare runs the 1.6→1.7 capsule, which
// vacuums the whole-record float rows (vectors kind 1) and the hnsw_graph
// rows from a populated estate, rebuilds the binary sidecar, releases the
// CorpusKit claim on vector_index 1 and stamps the estate format v1_7.
//
// Fixture: an estate stamped v1_6 whose vectors table carries binary rows
// (kind 0), whole-record float rows (kind 1) and Arctic span rows (kind 2),
// one hnsw_graph row, and the CorpusKit representation claims on lanes 0
// and 1.
//
// Tests:
//   1. After prepare: kind 1 and the graph rows are gone, the kind 0 and
//      kind 2 counts are unchanged, the lane-1 claim is released and the
//      lane-0 claim kept, the estate is stamped current (the chain runs on
//      through the 1.7→1.8 capsule after this one stamps v1_7), and the
//      binary lane returns the same ordered ids as before.
//   2. The capsule's report carries the counts; a second run deletes
//      nothing, releases nothing and reports v1_7 again; prepare afterwards
//      carries the estate to current.
//   3. The format values are pinned: v1_7 keeps its (1, 7) identity, above
//      v1_6 and below current.
//   4. Unstamped estate (nil stamp): prepare refuses it (`migrationRequired`),
//      leaves it unstamped and runs no capsule.
//   5. On a SQLite estate the `.vec` sidecar is rewritten by the capsule and
//      a fresh store loads it without a rebuild.
//   6. v1_5-stamped estate: the chain runs the 1.5→1.6 capsule and then this
//      one, ending at current (gated on the 1.5→1.6 capsule being compiled).
//   7. An estate whose manifest names a whole-record
//      provider keeps its rows and is still stamped v1_7; the span encoder
//      value vacuums like the default ensemble.
//   8. v1_7-stamped estate: the chain's `found < .v1_7` guard skips this
//      capsule, so the float rows, the graph row and the lane-1 claim survive
//      prepare and the estate still ends at current.

import CorpusKit
import EngramLib
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
@testable import SynapseKit
import Testing
import GeniusLocusKitMigrations

@testable import GeniusLocusKit
@testable import GLKMigrationV1_6ToV1_7

// Tests 1-3 are here; 4-6 are in WholeRecordFloatVacuumMigrationTests+UnstampedAndSQLite.swift, 7-8
// and the shared-store test in WholeRecordFloatVacuumMigrationTests+ProviderAndGuard.swift, and the
// fixture rows and estate helpers in the Support file.

@Suite("WholeRecordFloatVacuumMigration", .serialized)
struct WholeRecordFloatVacuumMigrationTests {

    // MARK: §1 The float and graph rows go, the binary and span rows stay, current stamped

    @Test
    func v1_6EstateLosesFloatAndGraphRowsAndKeepsTheRest() async throws {
        let storage = inMemory()
        let (kit, handle) = try await makeEstate(storage: storage, stampedAt: .v1_6)
        #expect(try await kindCount(storage, 0) == 2)
        #expect(try await kindCount(storage, 1) == 2)
        #expect(try await kindCount(storage, 2) == 2)
        #expect(try await graphCount(storage) == 1)
        #expect(try await claimLanes(storage) == [0, 1])
        let before = try await orderedIDs(storage)
        #expect(before == ["i1", "i2"])

        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(prep.format == .current)
        // Every historical chain ends in the 1.15 -> 1.16 derivation quality rank capsule,
        // which reports the preparation as migrated.
        #expect(prep.migrated == true)
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .current)
        #expect(try await kindCount(storage, 0) == 2)
        #expect(try await kindCount(storage, 1) == 0)
        #expect(try await kindCount(storage, 2) == 2)
        #expect(try await graphCount(storage) == 0)
        #expect(try await claimLanes(storage) == [0])
        #expect(try await orderedIDs(storage) == before)
    }

    // MARK: §2 The report carries the counts; a second run is a no-op

    @Test
    func reportCarriesTheCountsAndASecondRunIsANoOp() async throws {
        let storage = inMemory()
        let (kit, handle) = try await makeEstate(storage: storage, stampedAt: .v1_6)
        let first = try await kit.runWholeRecordFloatVacuumMigration(handle: handle, now: testNow)
        #expect(first == WholeRecordFloatVacuumMigrationReport(
            floatRows: 2, graphRows: 1, claimsReleased: 1, vacuumed: true, format: .v1_7))
        let second = try await kit.runWholeRecordFloatVacuumMigration(handle: handle, now: testNow)
        #expect(second == WholeRecordFloatVacuumMigrationReport(
            floatRows: 0, graphRows: 0, claimsReleased: 0, vacuumed: true, format: .v1_7))
        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        #expect(prep.format == .current)
        // Every historical chain ends in the 1.15 -> 1.16 derivation quality rank capsule,
        // which reports the preparation as migrated.
        #expect(prep.migrated == true)
        #expect(try await kindCount(storage, 0) == 2)
        #expect(try await kindCount(storage, 2) == 2)
        #expect(try await claimLanes(storage) == [0])
    }

    // MARK: §3 The format value is pinned

    @Test
    func formatValuesArePinned() {
        // The capsule stamps v1_7; later capsules carry the estate on to
        // `EstateFormatVersion.current`, which sits above v1_7.
        #expect(EstateFormatVersion.v1_7 == EstateFormatVersion(major: 1, minor: 7))
        #expect(EstateFormatVersion.v1_6 < EstateFormatVersion.v1_7)
        #expect(EstateFormatVersion.v1_7 < EstateFormatVersion.current)
    }

}

#endif // GLK_MIGRATION_V1_6_TO_V1_7
