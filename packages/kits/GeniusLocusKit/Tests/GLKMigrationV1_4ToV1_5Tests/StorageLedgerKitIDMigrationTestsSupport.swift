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

// Shared setup for the StorageLedgerKitIDMigrationTests suite: the owner, instant and rename pairs, the
// ledger seeder, the estate maker, the version reader and the SQLite pre-rename estate builder.

let testOwner = OwnerCredentials(ownerIdentifier: "test-owner-mig15")
let testNow = Date(timeIntervalSince1970: 1_756_000_000)
let pairs = GeniusLocusKit.storageLedgerKitIDRenames

/// Record a schema-version ledger row for `kitID` at `version` without
/// declaring any table: the same row the vector tier's stores leave behind
/// when they open an estate.
func seedLedger(_ storage: any Storage, kitID: String, version: Int) async throws {
    try await storage.migrate(to: SchemaDeclaration(kitID: kitID, version: version, tables: []))
}

/// An in-memory estate stamped at `stamp` (or unstamped when nil), carrying
/// the old vector-tier ledger rows when `withOldRows`, opened in a fresh
/// GeniusLocusKit instance.
func makeEstate(
    stampedAt stamp: EstateFormatVersion?,
    withOldRows: Bool = true
) async throws -> (kit: GeniusLocusKit, handle: EstateHandle, storage: InMemoryStorage) {
    let storage = InMemoryStorage(
        configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
    _ = try await LocusKit.Estate.create(storage: storage, owner: testOwner, now: testNow)
    if withOldRows {
        try await seedLedger(storage, kitID: pairs.vectorStore.from, version: 6)
        try await seedLedger(storage, kitID: pairs.representationClaims.from, version: 1)
    }
    if let stamp {
        try await EstateFormatStore(storage: storage).stamp(stamp, now: testNow)
    }
    let kit = GeniusLocusKit()
    let handle = try await kit.open(
        storage: storage,
        owner: testOwner,
        identityKeyStore: InMemoryEstateIdentityKeyStore(), now: testNow
    )
    return (kit, handle, storage)
}

func version(_ storage: any Storage, _ kitID: String) async throws -> Int {
    try await storage.currentSchemaVersion(for: kitID)
}

extension StorageLedgerKitIDMigrationTests {
    /// Build a SQLite estate that a pre-rename runtime left behind: the
    /// vector tables at their current layout, one `vectors` row at
    /// generation 3, and the ledger row under the OLD id. Then (optionally)
    /// run the catalog, wire the renamed store's schema, and report the
    /// `vectors` row count, that row's generation, and the ledger versions
    /// under the NEW and the OLD id.
    func sqliteVectorStateAfterWire(
        prepareFirst: Bool
    ) async throws -> (rows: Int, generation: Int64, newVersion: Int, oldVersion: Int) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glk-mig15-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Removed on every exit, pass or throw, with everything the estate
        // wrote inside it.
        defer { try? FileManager.default.removeItem(at: dir) }
        let storage = try SQLiteStorage(configuration: EstateConfiguration(
            estateID: UUID(),
            backend: .sqlite(url: dir.appendingPathComponent("estate.sqlite"), busyTimeout: 5.0)))
        _ = try await LocusKit.Estate.create(storage: storage, owner: testOwner, now: testNow)

        // The current vector layout, recorded under the pre-rename id.
        let current = VectorStore.schemaDeclaration
        let legacy = SchemaDeclaration(
            kitID: pairs.vectorStore.from,
            version: current.version,
            tables: current.tables,
            indices: current.indices,
            migrations: current.migrations)
        try await storage.migrate(to: legacy)
        _ = try await storage.rowStore.insert(table: "vectors", values: [
            "id": .uuid(UUID()),
            "item_id": .text("item-1"),
            "vector_index": .int(0),
            "model_id": .text("model-1"),
            "model_version": .text("1"),
            "kind": .int(0),
            "dim": .int(4),
            "payload": .blob(Data([0, 1, 2, 3])),
            "scale": .null,
            "filed_at": .timestamp(testNow),
            "ext": .null,
            "generation": .int(3),
        ])
        try await EstateFormatStore(storage: storage).stamp(.v1_4, now: testNow)

        let kit = GeniusLocusKit()
        let handle = try await kit.open(
            storage: storage, owner: testOwner, identityKeyStore: InMemoryEstateIdentityKeyStore(), now: testNow)
        if prepareFirst {
            _ = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: testNow, offlineUpgrade: true)
        }
        // The renamed store's open: its ladder applied under the new id.
        try await storage.migrate(to: current)
        let vectors = try await storage.rowStore.query(table: "vectors")
        var generation: Int64 = -1
        if case let .int(value)? = vectors.first?["generation"] { generation = value }
        let newVersion = try await storage.currentSchemaVersion(for: pairs.vectorStore.to)
        let oldVersion = try await storage.currentSchemaVersion(for: pairs.vectorStore.from)
        try await kit.close(handle)
        await storage.close()
        return (vectors.count, generation, newVersion, oldVersion)
    }
}

#endif // GLK_MIGRATION_V1_4_TO_V1_5
