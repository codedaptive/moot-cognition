// PostureDeclarationStampChainTests.swift
//
// Gates for the GLK 1.18 -> 1.19 posture declaration stamp hop (S-186). The
// ruling bumps the current estate format to 1.19 and adds a hop that writes
// only the format stamp: no data changes, and only `mootx01 upgrade` reaches it.
//
//   G1  `EstateFormatVersion.current` is the 1.19 literal.
//   G2  A 1.18 estate through `GLKMigrationCatalog.prepare(offlineUpgrade: true)`
//       returns 1.19, the stamp reads 1.19, and every table except the format
//       stamp table holds the same rows before and after.
//   G3  A 1.17 estate through the same entry ends at 1.19.
//   G4  A fresh provision stamps 1.19.
//
// Every expected value is the literal 1.19, built from its components. A gate
// that compared against `.current` alone would pass on any build whose
// `current` names the same value, including the pre-bump one.

import CorpusKit
import Foundation
@testable import GeniusLocusKit
import GeniusLocusKitMigrations
import GeniusLocusKitTestSupport
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import Testing

@Suite("Posture declaration stamp chain", .scratchDirectory)
struct PostureDeclarationStampChainTests {
    /// A fixed instant, so no test depends on the wall clock.
    let now = Date(timeIntervalSince1970: 1_790_400_000)

    // MARK: - G1

    @Test("G1: the current estate format is the 1.19 literal")
    func currentFormatIsV1_19() {
        #expect(EstateFormatVersion.current == format1_19)
    }

    // MARK: - G2

    @Test("G2: a 1.18 estate through the offline catalog ends at 1.19, and no other table's rows change")
    func v1_18EstateEndsAtV1_19WithOtherRowsUnchanged() async throws {
        let kit = GeniusLocusKit()
        let url = TestScratch.directory
            .appendingPathComponent("posture-1_18-\(UUID().uuidString).sqlite3")
        // A 1.18 estate carries bit 16 on every tombstone, so the fixture's
        // tombstone is marked. Nothing in it is a legacy tombstone for the hop.
        let (handle, storage) = try await openEstate(
            kit, at: url, stamp: .v1_18,
            tombstones: [(contentID: "marked", sharedRowsRetained: true)])
        let rowsBefore = try await tableRows(storage)

        let preparation = try await GLKMigrationCatalog.prepare(
            kit: kit, handle: handle, now: now.addingTimeInterval(60), offlineUpgrade: true)
        #expect(preparation.format == format1_19)
        // Bound before the expectation, so a failure prints the stamp it read.
        let stamped = try await EstateFormatStore(storage: storage).readIfPresent()
        #expect(stamped == format1_19)

        let rowsAfter = try await tableRows(storage)
        let changed = changedTables(rowsBefore, rowsAfter)
        #expect(changed.isEmpty, "the hop changed rows outside the format stamp in: \(changed)")

        try await kit.close(handle)
        await storage.close()
    }

    // MARK: - G3

    @Test("G3: a 1.17 estate through the offline catalog ends at 1.19")
    func v1_17EstateEndsAtV1_19() async throws {
        let kit = GeniusLocusKit()
        let url = TestScratch.directory
            .appendingPathComponent("posture-1_17-\(UUID().uuidString).sqlite3")
        let (handle, storage) = try await openEstate(
            kit, at: url, stamp: .v1_17,
            tombstones: [
                (contentID: "legacy", sharedRowsRetained: false),
                (contentID: "marked", sharedRowsRetained: true),
            ])

        let preparation = try await GLKMigrationCatalog.prepare(
            kit: kit, handle: handle, now: now.addingTimeInterval(60), offlineUpgrade: true)
        #expect(preparation.format == format1_19)
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == format1_19)

        try await kit.close(handle)
        await storage.close()
    }

    // MARK: - G4

    @Test("G4: a fresh provision stamps 1.19")
    func freshProvisionStampsV1_19() async throws {
        let kit = GeniusLocusKit()
        let storage = InMemoryStorage(configuration: EstateConfiguration(
            estateID: UUID(), backend: .inMemory))
        let handle = try await kit.provision(
            newDatabase: try await newEstateDatabase(storage),
            storage: storage,
            owner: OwnerCredentials(ownerIdentifier: "posture-declaration-fresh-provision"),
            params: EstateProvisionParams(
                estateName: "PostureDeclarationFreshProvision", kind: .glk,
                zoomWindowLow: 1, zoomWindowHigh: 10,
                frameworkProfile: "KnowledgeWork", syncMode: .none), now: now)
        #expect(try await EstateFormatStore(storage: storage).readIfPresent() == format1_19)
        try await kit.close(handle)
    }
}
