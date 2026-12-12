import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import GeniusLocusKitMigrations
@testable import GeniusLocusKit

// Shared setup for the CreationEntryTests suite: the current-layout kit ids, the InMemory and
// SQLite estates opened as every host opens them, and the layout and refusal expectations.

extension CreationEntryTests {
    /// The kit ids of the six schemas the creation entry opens, besides the
    /// format stamp. The wing lexicon payload's id is spelled out
    /// (`WingLexiconStore.payloadSchemaDeclaration.kitID`): this test target
    /// does not link CorpusKitProviders.
    var currentLayout: [String] {
        [GeniusLocusKitSchema.estateSchemaDeclaration.kitID, DerivationStore.schemaDeclaration.kitID,
         FactDerivationBindingStore.schemaDeclaration.kitID, "CorpusKitWingLexicon",
         FactCanonicalValueStore.schemaDeclaration.kitID, PreferredWorkerStore.schemaDeclaration.kitID]
    }

    /// The layout schemas a refusal must leave unregistered. The composite is
    /// left out: LocusKit's estate creation registers tables of its own.
    var layoutAfterTheStore: [String] { Array(currentLayout.dropFirst()) }

    func open(_ storage: any Storage) async throws -> (GeniusLocusKit, EstateHandle) {
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner, now: now)
        let kit = GeniusLocusKit()
        let handle = try await kit.open(storage: storage, owner: owner,
                                        identityKeyStore: InMemoryEstateIdentityKeyStore(), now: now)
        return (kit, handle)
    }

    /// An InMemory estate; `classify` runs before the store opens on it.
    func inMemoryEstate() async throws -> (EstateDatabaseState, GeniusLocusKit, EstateHandle, any Storage) {
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        let state = try await EstateDatabaseClassifier.classify(storage: storage)
        let (kit, handle) = try await open(storage)
        return (state, kit, handle, storage)
    }

    /// A SQLite estate at `url`; `sqliteFile` runs before the store opens on it.
    func sqliteEstate(at url: URL) async throws -> (NewEstateDatabase?, GeniusLocusKit, EstateHandle, SQLiteStorage) {
        let token = try EstateDatabaseClassifier.sqliteFile(at: url)
        let storage = try SQLiteStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .sqlite(url: url, busyTimeout: 5.0)))
        let (kit, handle) = try await open(storage)
        return (token, kit, handle, storage)
    }

    func scratchURL(_ name: String) -> URL {
        TestScratch.directory.appendingPathComponent("\(name)-\(UUID().uuidString).sqlite3")
    }

    func expectCurrentLayout(_ storage: any Storage) async throws {
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == .current, "stamped current")
        for schema in currentLayout {
            #expect(try await storage.currentSchemaVersion(for: schema) > 0, "\(schema) is registered")
        }
    }

    func expectNothingCreated(_ storage: any Storage) async throws {
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == nil, "no stamp was written")
        for schema in layoutAfterTheStore {
            #expect(try await storage.currentSchemaVersion(for: schema) == 0, "\(schema) was not created")
        }
    }

    func expectPrepareRefuses(_ kit: GeniusLocusKit, _ handle: EstateHandle, _ storage: any Storage) async throws {
        for offline in [false, true] {
            await #expect(throws: GLKMigrationCatalogError.migrationRequired) {
                _ = try await GLKMigrationCatalog.prepare(kit: kit, handle: handle, now: now, offlineUpgrade: offline)
            }
            try await expectNothingCreated(storage)
        }
    }
}
