import Foundation
import GeniusLocusKitMigrations
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import PersistenceKitInMemory
import PersistenceKitTestSupport
import Testing

// P14DerivationCoordinationMigrationTests: a schema 47, format 1.10 estate prepared offline after
// the current Locus opener.

extension P14DerivationCoordinationMigrationTests {
    @Test("schema 47 and format 1.10 prepare offline after the current Locus opener")
    func schema47OfflinePreparationKeepsLocusOwnership() async throws {
        guard let floor = GLKMigrationCatalog.compiledFloor, floor <= .v1_10 else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("estate.sqlite")
        let owner = OwnerCredentials(ownerIdentifier: "old47-offline-upgrade")
        let estateID = UUID()
        let configuration = EstateConfiguration(estateID: estateID, backend: .sqlite(url: url, busyTimeout: 5))
        let oldStorage = try SQLiteStorage(configuration: configuration)
        let frozen = GeniusLocusKitSchema.preP03EstateSchemaDeclaration
        let locus = LocusKitSchema.schema
        let locusNames = Set(locus.tables.map(\.name))
        try await oldStorage.open(schema: SchemaDeclaration(kitID: locus.kitID, version: 20,
            tables: frozen.tables.filter { locusNames.contains($0.name) }, indices: locus.indices))
        try await oldStorage.open(schema: SchemaDeclaration(kitID: GeniusLocusKitSchema.kitID, version: 47,
            tables: frozen.tables, indices: frozen.indices))
        // Obtain valid synthetic estate metadata without ever opening the old
        // SQLite file through a current schema constructor.
        let seed = InMemoryStorage(configuration: EstateConfiguration(estateID: estateID, backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: seed, owner: owner, now: now)
        for table in frozen.tables where locusNames.contains(table.name) {
            for row in try await seed.rowStore.query(table: table.name, where: nil, orderBy: [], limit: nil, offset: nil) {
                let columns = Set(table.columns.map(\.name))
                _ = try await oldStorage.rowStore.insert(table: table.name, values: row.values.filter { columns.contains($0.key) })
            }
        }
        await seed.close()
        try await fact("old47-unbound", source: "", storage: oldStorage)
        let before = try await row("old47-unbound", oldStorage)
        #expect(before["derivation_result_id"] == nil)
        #expect(try await oldStorage.currentSchemaVersion(for: GeniusLocusKitSchema.kitID) == 47)
        try await EstateFormatStore(storage: oldStorage).stamp(.v1_10, now: now)
        await oldStorage.close()

        let storage = try SQLiteStorage(configuration: configuration)
        let kit = GeniusLocusKit()
        let handle = try await kit.open(storage: storage, owner: owner, identityKeyStore: InMemoryEstateIdentityKeyStore(), now: now)
        #expect(try await storage.currentSchemaVersion(for: LocusKitSchema.kitID) == LocusKitSchema.version)
        let result = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: true)
        #expect(result.format == .current && result.migrated)
        #expect(try await storage.currentSchemaVersion(for: GeniusLocusKitSchema.kitID) == GeniusLocusKitSchema.version)
        let after = try await row("old47-unbound", storage)
        #expect(after["derivation_result_id"] == .null)
        for (key, value) in before.values { #expect(after[key] == value) }
        for table in GeniusLocusKitSchema.estateSchemaDeclaration.tables {
            _ = try await storage.rowStore.count(table: table.name, where: nil)
        }
        let retry = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle,
            now: now.addingTimeInterval(1), offlineUpgrade: true)
        #expect(retry.format == .current && !retry.migrated)
        try await kit.close(handle)
        await storage.close()
        let reopened = try SQLiteStorage(configuration: configuration)
        try await reopened.openExisting(schema: GeniusLocusKitSchema.estateSchemaDeclaration)
        #expect(try await row("old47-unbound", reopened)["derivation_result_id"] == .null)
        await reopened.close()
    }
}
