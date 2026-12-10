import Testing
import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import GeniusLocusKitMigrations
import SQLCipher
@testable import GeniusLocusKit

// GeometryNormalizationTests §7 and §11: a failed precondition parks the capsule without throwing,
// and a sibling created before a failure is removed.

extension GeometryNormalizationTests {
    // MARK: - §7 Precondition park: read-only path

    @Test("Read-only estate path parks the capsule without throwing")
    func preconditionParkReadOnlyPathNoThrow() async throws {
        let url = TestScratch.directory
            .appendingPathComponent("glk-geo-rdonly-\(UUID().uuidString).sqlite3")
        // Restore write permissions in defer so FileManager can clean up.
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: url.path)
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        let (kit, handle, _) = try await makeGeometryEstate(at: url, rowCount: 2)

        // Make the file read-only AFTER the estate is open (so kit.open() succeeded).
        // The geometry capsule must detect the write-failure precondition and park the
        // lane record rather than throwing.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o444], ofItemAtPath: url.path)

        // Should not throw — the capsule parks and returns migrated=false.
        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)
        #expect(prep.migrated == false, "parked capsule must report migrated=false")
    }

    // MARK: - §7b Precondition park: sibling-creation failure (insufficient-disk simulation)

    @Test("Sibling-creation failure parks the capsule without throwing")
    func preconditionParkSiblingCreationFailureNoThrow() async throws {
        // Use a subdirectory so we can make it read-only — blocking the capsule from
        // creating its sibling file (.geo_normalize_tmp.sqlite3) — while the already-open
        // estate file itself remains readable (SQLite holds the open file descriptor).
        let dir = TestScratch.directory
            .appendingPathComponent("glk-geo-sib-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("estate.sqlite3")

        defer {
            // Restore write permission before cleanup so FileManager can remove the dir.
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }

        let (kit, handle, _) = try await makeGeometryEstate(at: url, rowCount: 2)

        // Make the parent directory read-only so the sibling cannot be created.
        // The estate file is already open; blocking new file creation is sufficient
        // to force the createFile step (Step 2) to fail inside normalizeGeometry().
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)

        // Should not throw — the capsule catches the createFile error and parks.
        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)
        #expect(prep.migrated == false, "parked capsule must report migrated=false")
    }

    // MARK: - §11 Sibling removed on failure after creation

    @Test("Sibling is removed when a failure occurs after its creation")
    func siblingRemovedOnFailureAfterCreation() async throws {
        // Use a subdirectory so the estate URL is predictable and the sibling URL
        // can be computed without accessing internals.
        let dir = TestScratch.directory
            .appendingPathComponent("glk-geo-failclean-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("estate.sqlite3")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }

        let (kit, handle, _) = try await makeGeometryEstate(at: url, rowCount: 2)

        // Compute the sibling URL using the same derivation as normalizeGeometry().
        let siblingURL = url
            .deletingLastPathComponent()
            .appendingPathComponent(
                url.deletingPathExtension().lastPathComponent + ".geo_normalize_tmp.sqlite3")

        // Hook: revoke all permissions on the newly-created sibling so the ATTACH
        // step fails with SQLITE_CANTOPEN. unlink() (called by removeItem in the
        // catch block) checks the parent directory's write bit, not the file's own
        // mode, so the 0000-file can be removed by the cleanup path.
        _geometryNormalizationTestHookAfterSiblingCreation = { @Sendable s in
            try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: s.path)
        }
        defer {
            // Restore mode so FileManager can remove it if cleanup somehow failed.
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: siblingURL.path)
            _geometryNormalizationTestHookAfterSiblingCreation = nil
        }

        // The capsule catches the ATTACH failure and parks.
        let prep = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)
        #expect(prep.migrated == false, "capsule must park on ATTACH failure")

        // No stale sibling must remain after the failure path ran.
        #expect(!FileManager.default.fileExists(atPath: siblingURL.path),
                "sibling must be removed by the catch block — cleanup path missing or broken")
    }
}
