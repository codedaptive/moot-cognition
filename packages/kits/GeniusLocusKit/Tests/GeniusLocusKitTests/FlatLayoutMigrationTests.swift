#if GLK_MIGRATION_FLAT_LAYOUT_TO_CATALOG

// FlatLayoutMigrationTests.swift
//
// Verifies the flat-layout → catalog-layout adoption over temporary
// directories: nothing to move on a clean directory, a full move of every
// owned file including the legacy no-encrypt marker, a partial set (no WAL
// or SHM present) moving only what exists, refusal when both layouts hold a
// database, a non-default or transient record left alone, resumption
// after an interrupted move that already carried some siblings across, the
// key relocation hook running before the database moves (and not at all
// when the move refuses), and the both-present reclaim: a catalog estate
// holding only the product's seeded charter hints is retired and the flat
// estate moved in, while user content keeps the refusal and preserves the flat
// files and catalog database bytes. The proof accepts a seeded estate and
// refuses absent, empty, foreign-shape, user-content and rollback-journal
// candidates; snapshots permit newly created WAL and SHM entries and require
// a new WAL to be empty.
//
// The open-level seam (the first `EstateCatalog.open()` adopts, an open that
// finds both layouts refuses) is pinned in EstateCatalogTests, the suite
// that owns the configuration-directory override.
//
// The tests that take the default hook probe the Keychain read-only for
// accounts no estate has; nothing is minted.
//
// The move tests live in FlatLayoutMigrationTests+Move.swift, the seeded-only
// proof tests in FlatLayoutMigrationTests+Proof.swift and the both-present
// reclaim tests in FlatLayoutMigrationTests+Reclaim.swift.

import Foundation
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import SubstrateTypes
import Testing
@testable import GeniusLocusKit   // moveOrder, to pin the fixture against the move's list; seedDefaultWings

@Suite("FlatLayoutMigration", .scratchDirectory)
struct FlatLayoutMigrationTests {
    static let captureNow = Date(timeIntervalSince1970: 1_709_618_828)

    func makeConfigurationDirectory() throws -> URL {
        let url = TestScratch.directory
            .appendingPathComponent("flat-layout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func defaultRecord(in configuration: URL) -> EstateRecord {
        EstateRecord(
            name: EstateCatalog.defaultName,
            directory: configuration
                .appendingPathComponent(EstateCatalogNames.databasesFolder, isDirectory: true)
                .appendingPathComponent(EstateCatalog.defaultName, isDirectory: true))
    }

    func write(_ names: [String], in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in names {
            try Data(name.utf8).write(to: directory.appendingPathComponent(name, isDirectory: false))
        }
    }

    func exists(_ name: String, in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    // MARK: - The both-present reclaim

    /// A real plaintext LocusKit estate at the record's database path, seeded
    /// with the default wings' charter hints exactly as a registered serve
    /// seeds them, plus whatever `also` captures into it.
    func seedCatalogEstate(at record: EstateRecord,
                                   also: ((GeniusLocusKit, EstateHandle) async throws -> Void)? = nil) async throws {
        try FileManager.default.createDirectory(at: record.directory, withIntermediateDirectories: true)
        let storage = try SQLiteStorage(configuration: EstateConfiguration(
            estateID: UUID(), backend: .sqlite(url: record.databaseURL)))
        let owner = OwnerCredentials(ownerIdentifier: "flat-layout-tests")
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner, now: fixedReferenceTime)
        let kit = GeniusLocusKit()
        let handle = try await kit.open(storage: storage, owner: owner, identityKeyStore: InMemoryEstateIdentityKeyStore(), now: fixedReferenceTime)
        try await kit.seedDefaultWings(for: handle, now: Date(timeIntervalSince1970: 1_700_000_000))
        try await also?(kit, handle)
        try await kit.close(handle)
        await storage.close()
    }

    struct Snapshot {
        let database: Data
        let wal: Data?
        let estateListing: [String]
        let configurationListing: [String]
        let flatFiles: [String: Data]
    }

    func snapshot(configuration: URL, record: EstateRecord) throws -> Snapshot {
        let fm = FileManager.default
        let wal = URL(fileURLWithPath: record.databaseURL.path + "-wal")
        let flatFiles = try Dictionary(uniqueKeysWithValues: FlatLayoutMigration.moveOrder.compactMap { name in
            let url = configuration.appendingPathComponent(name)
            return fm.fileExists(atPath: url.path) ? (name, try Data(contentsOf: url)) : nil
        })
        return try Snapshot(
            database: Data(contentsOf: record.databaseURL),
            wal: fm.fileExists(atPath: wal.path) ? Data(contentsOf: wal) : nil,
            estateListing: fm.contentsOfDirectory(atPath: record.directory.path).sorted(),
            configurationListing: fm.contentsOfDirectory(atPath: configuration.path).sorted(),
            flatFiles: flatFiles)
    }

    func expectUnchanged(_ before: Snapshot, configuration: URL, record: EstateRecord) throws {
        let after = try snapshot(configuration: configuration, record: record)
        #expect(after.database == before.database, "main database bytes remain unchanged")
        if let wal = before.wal {
            #expect(after.wal == wal, "existing WAL bytes remain unchanged")
        } else if let wal = after.wal {
            #expect(wal.isEmpty, "a newly created WAL must be empty")
        }
        let added = Set(after.estateListing).subtracting(before.estateListing)
        let removed = Set(before.estateListing).subtracting(after.estateListing)
        #expect(removed.isEmpty, "existing estate directory entries remain")
        #expect(added.isSubset(of: [record.databaseURL.lastPathComponent + "-wal",
                                    record.databaseURL.lastPathComponent + "-shm"]))
        #expect(after.configurationListing == before.configurationListing)
        #expect(after.flatFiles == before.flatFiles)
    }
}

#endif
