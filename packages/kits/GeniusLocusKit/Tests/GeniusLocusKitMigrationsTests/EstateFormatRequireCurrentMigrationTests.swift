// EstateFormatRequireCurrentMigrationTests.swift
//
// The upgrade-path and foreign-geometry halves of the check-only format gate,
// `EstateFormatStore.requireCurrent()` (S-125, R-287). The typed vectors are in
// GeniusLocusKitTests/EstateFormatRequireCurrentTests.swift and the recording decorator
// in GeniusLocusKitTests/CallRecordingStorage.swift and CallRecordingRowStore.swift.
//
//   - A 1.17 estate is refused by the check before any upgrade, and the refusal
//     leaves its file and -wal unchanged.
//   - The retained offline upgrade, `GLKMigrationCatalog.prepare`, is the only
//     path that converts it. The file changes there, and the check passes after.
//   - A 1.19 estate whose file carries reserve=12 (foreign geometry) is accepted
//     by the check and is not normalized. Normalization is an upgrade-path step,
//     so the check must leave the reserve byte and the file alone.
//
// The estate-file snapshot and the raw reserve=12 fixture are in
// EstateFormatRequireCurrentMigrationTestsSupport.swift.

import Foundation
import Testing
@testable import GeniusLocusKit
import GeniusLocusKitMigrations
import LocusKit
import PersistenceKit
import PersistenceKitSQLite
import SQLCipher

// MARK: - Suite

@Suite("EstateFormatRequireCurrentTests", .scratchDirectory)
struct EstateFormatRequireCurrentTests {
    /// A fixed instant, so no test depends on the wall clock.
    private let now = Date(timeIntervalSince1970: 1_790_400_000)

    @Test("a current 1.19 estate with foreign geometry (reserve=12) is accepted, and the check does not normalize it")
    func currentForeignGeometryIsAcceptedUnnormalized() async throws {
        let url = TestScratch.directory
            .appendingPathComponent("glk-require-current-geometry-\(UUID().uuidString).sqlite3")
        try makeReserve12File(at: url)
        let storage = try SQLiteStorage(configuration: EstateConfiguration(
            estateID: UUID(), backend: .sqlite(url: url, busyTimeout: 5.0)))
        try await EstateFormatStore(storage: storage).stamp(.current, now: now)
        #expect(try reserveByte(at: url) == 12, "precondition: the fixture carries reserve=12")

        let before = EstateFiles(at: url)
        try await EstateFormatStore(storage: storage).requireCurrent()
        #expect(EstateFiles(at: url) == before, "requireCurrent() changed the estate file or its -wal")
        #expect(try reserveByte(at: url) == 12, "requireCurrent() normalized the reserve away")
        await storage.close()
    }

    @Test("a 1.17 estate is refused before any upgrade and the refusal changes nothing; the retained offline upgrade converts it; the check then passes")
    func explicitUpgradeThenCheckPasses() async throws {
        let url = TestScratch.directory
            .appendingPathComponent("glk-require-current-upgrade-\(UUID().uuidString).sqlite3")
        let owner = OwnerCredentials(ownerIdentifier: "owner-estate-format-require-current-upgrade")
        let kit = GeniusLocusKit()
        let storage = try SQLiteStorage(configuration: EstateConfiguration(
            estateID: UUID(), backend: .sqlite(url: url, busyTimeout: 5.0)))
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner, now: now)
        try await EstateFormatStore(storage: storage).stamp(.v1_17, now: now)
        let handle = try await kit.open(
            storage: storage, owner: owner, identityKeyStore: InMemoryEstateIdentityKeyStore(), now: now)

        // The check refuses the 1.17 estate with the exact typed error, and the
        // refusal does not change the file or its -wal.
        let before = EstateFiles(at: url)
        await #expect(throws: EstateFormatError.unsupported(found: .v1_17, current: .current)) {
            try await EstateFormatStore(storage: storage).requireCurrent()
        }
        #expect(EstateFiles(at: url) == before, "the refused check changed the estate file or its -wal")

        // The retained offline upgrade writes the estate. The assertion below proves
        // only that the write happened: the file's bytes change. The returned
        // preparation reports the current format. The requireCurrent() check after the
        // upgrade is what shows admission. Neither the byte change nor the result
        // proves content conversion, and this fixture has no legacy tombstone content,
        // so content conversion is not asserted here. The label above and the message
        // on the byte assertion use "converts" and "converted" in the broad sense of
        // a version upgrade.
        let preparation = try await GLKMigrationCatalog.prepare(
            kit: kit, handle: handle, now: now.addingTimeInterval(60), offlineUpgrade: true)
        #expect(preparation.format == .current)
        #expect(EstateFiles(at: url) != before, "the retained upgrade converted the estate, so its file must change")

        // After the upgrade the same check passes.
        try await EstateFormatStore(storage: storage).requireCurrent()

        try await kit.close(handle)
        await storage.close()
    }
}
