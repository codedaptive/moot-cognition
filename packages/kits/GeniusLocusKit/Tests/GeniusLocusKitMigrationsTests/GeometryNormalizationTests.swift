// GeometryNormalizationTests.swift
//
// Test suite for the geometry normalization capsule (all tests GREEN).
//
// Covers:
//   1. Injected-reserve fixture: SQLite file with reserve=12 (raw sqlite3_file_control
//      set before first write — the mechanism that Apple's SEE-provisioned sqlite3 uses).
//   2. Apple-provenance fixture (macOS only): file created by /usr/bin/sqlite3, which
//      mints reserve=12 files via the system's SEE-provisioned engine.
//   3. Foreign-geometry estate normalizes through the migration lane; VACUUM succeeds after.
//   4. Idempotence: second lane run produces no migration record (no second normalization).
//   5. Parity: row and schema counts equal after normalization.
//   6. Pass-through: encrypted and reserve=0 plaintext estates — lane returns migrated=false.
//   7. Precondition park: read-only file path parks without throwing.
//   8. Swift-only: post-swap file carries Data Protection class and 0600 permissions.
//   9. Sibling has 0600 permissions at creation, before ATTACH.
//  10. Estate file is 0600 after successful normalization, regression guard.
//  11. Two tests labelled §11: the sibling is removed by the catch block on failure after
//      creation (+Park); a refused estate is left byte for byte unchanged (+Refused).

import Testing
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import GeniusLocusKitMigrations
import SQLCipher

@testable import GeniusLocusKit

// MARK: - Tests

// `.serialized` is required by the two tests that set PersistenceKit's
// `_geometryNormalizationTestHookAfterSiblingCreation` (GeometryNormalizationTestHook.swift). That hook
// those two tests must not overlap each other. They are `siblingHas0600PermissionsWhileItExists`
// (GeometryNormalizationTests+FileAttributes.swift) and `siblingRemovedOnFailureAfterCreation`
// (GeometryNormalizationTests+Park.swift). `.serialized` orders this suite's tests only; it
// does not order them against other suites.
@Suite("GeometryNormalizationCapsule", .serialized, .scratchDirectory)
struct GeometryNormalizationTests {
    let now = Date(timeIntervalSince1970: 1_755_000_000)

    // MARK: - §1 Injected-reserve estate normalizes at first open

    @Test("Injected-reserve estate normalizes through the migration lane; VACUUM succeeds")
    func injectedReserveEstateNormalizesAtFirstOpen() async throws {
        let url = TestScratch.directory
            .appendingPathComponent("glk-geo-injected-\(UUID().uuidString).sqlite3")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        let (kit, handle, storage) = try await makeGeometryEstate(at: url, rowCount: 5)

        // Precondition: raw fixture has reserve=12 before the lane runs.
        let reserveBefore = try #require(try readReserveBytes(at: url))
        #expect(reserveBefore == 12, "test fixture must have reserve=12 before prepare()")

        // The fixture is stamped current: prepare runs the geometry capsule on its
        // current-stamp path before returning.
        _ = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)

        // The normalized estate has zero reserved bytes per page.
        let reserveAfter = try #require(try readReserveBytes(at: url))
        #expect(reserveAfter == 0, "migration lane must normalize reserve to 0")

        // VACUUM must succeed on the normalized estate.
        let maintenanceReport = try await storage.performMaintenance()
        #expect(maintenanceReport.performed, "VACUUM must run successfully after normalization")
    }

    // MARK: - §4 Idempotence

    @Test("Second lane run produces no normalization work (migrated=false, no throw)")
    func idempotenceSecondRunNoRecord() async throws {
        let url = TestScratch.directory
            .appendingPathComponent("glk-geo-idem-\(UUID().uuidString).sqlite3")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        let (kit, handle, _) = try await makeGeometryEstate(at: url, rowCount: 3)

        // First run — normalizes.
        _ = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)

        // Second run — estate is already current; must not perform further work.
        let prep2 = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)
        #expect(prep2.migrated == false, "second prepare must not report migration work")
    }

    // MARK: - §5 Parity

    @Test("Row count in fixture_rows matches original after normalization")
    func rowCountParityAfterNormalization() async throws {
        let url = TestScratch.directory
            .appendingPathComponent("glk-geo-parity-\(UUID().uuidString).sqlite3")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        let expectedRowCount = 7
        let (kit, handle, storage) = try await makeGeometryEstate(at: url, rowCount: expectedRowCount)
        _ = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)

        // All rows survive the sqlcipher_export swap.
        let rows = try await storage.rowStore.query(
            table: "fixture_rows", where: nil, orderBy: [], limit: nil, offset: nil)
        #expect(rows.count == expectedRowCount, "all \(expectedRowCount) rows must survive normalization")
    }
}
