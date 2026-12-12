// EstateSettingGuardTests.swift
// EstateSettingGuardTests: the setting key guard, guarded reads and the fold's failure cases.

import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import SQLite3
@testable import GeniusLocusKit

/// One verdict per key, shared with Rust `the_key_guard_vector_matches_swift`.
let estateSettingKeyVector: [(String, Bool)] = [
    ("consolidation", true), ("fact_confidence_floor", true), ("modes_config", true),
    ("feature_preference.fact-extraction", true), ("device_execution.phone.lattice-score", true),
    ("feature_preference.fact_judge_jev.key", true),
    ("feature_preference.", false), ("device_execution.", false), ("CONSOLIDATION", false),
    ("Feature_Preference.x", false), ("feature_preference.\u{0301}", false), ("feature_preference.\u{200D}", false),
    ("feature_preference\u{FF0E}x", false), ("consolidati\u{0435}n", false), ("consolidation\u{0}", false),
    ("consolidation ", false), ("fact_judge_jev.key", false), ("recall.effort", false), ("estate_uuid", false),
    ("lane_weights", false),
    ("feature_preference.x\u{0301}", false), ("feature_preference.\u{00E9}", false),
    ("feature_preference. x", false), ("feature_preference.a\u{200D}", false),
]

/// Run `sql` on the SQLite file at `url` (a fixture, plaintext).
private func exec(_ sql: String, at url: URL) throws {
    var db: OpaquePointer?
    let opened = try SQLiteOpen.sqliteOpenV2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
    #expect(opened == SQLITE_OK)
    defer { sqlite3_close(db) }
    #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "\(sql)")
}

@Suite("Estate settings — guards and failures", .scratchDirectory)
struct EstateSettingGuardTests {
    @Test("the key guard gives the shared vector's verdict for every key")
    func keyGuardVector() {
        for (key, verdict) in estateSettingKeyVector {
            #expect(EstateSettingKeys.contains(key) == verdict, "\(key.unicodeScalars.map { String($0.value, radix: 16) })")
        }
    }

    @Test("reads are guarded as writes are: no Jev, closed or level row reads through the settings surface")
    func guardedReads() async throws {
        let table = memoryTable()
        _ = try await table.setJevJudge(judge: "on", key: "fixture-jev-key-NOT-REAL-7f3a9c", clearKey: false,
                                    allowPlaintextKey: true, now: fixedNow)
        try await table.set(.recallEffort, to: "high", now: fixedNow)
        try await table.setQualityLevel(kind: FactQualityLevelSetting.kinds[0], level: "95", now: fixedNow)
        #expect(try await table.setting("fact_judge_jev.key") == nil)
        #expect(try await table.setting("recall.effort") == nil)
        #expect(try await table.setting(FactQualityLevelSetting.key(FactQualityLevelSetting.kinds[0])) == nil)
        #expect(try await table.settings(prefix: "fact_judge_jev.").isEmpty)
        #expect(try await table.settings(prefix: "fact_extraction.level.").isEmpty)
        #expect(try await table.settings(prefix: "").isEmpty)
    }

    @Test("a family listing drops a raw row whose key fails the setting guard")
    func listingDropsUnguardedRows() async throws {
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        let table = EstatePreferenceTable(storage: storage)
        try await table.setSetting("feature_preference.ok", to: "1", now: fixedNow)
        for key in ["feature_preference. x", "feature_preference.x\u{0301}"] {
            _ = try await storage.rowStore.upsert(table: EstatePreferenceTable.tableName, values: [
                "key": .text(key), "value": .text("2"), "updated_at": .text("2026-01-01T00:00:00Z")],
                conflictColumns: ["key"])
        }
        #expect(try await table.settings(prefix: EstateSettingKeys.featurePreferencePrefix) == ["feature_preference.ok": "1"])
    }


    @Test("the handle-scoped manifest writer refuses a setting key")
    func setMetaRefusesSettings() async throws {
        let kit = GeniusLocusKit()
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        let owner = OwnerCredentials(ownerIdentifier: "meta")
        _ = try await LocusKit.Estate.create(storage: storage, owner: owner, now: fixedReferenceTime)
        let handle = try await kit.open(storage: storage, owner: owner, identityKeyStore: InMemoryEstateIdentityKeyStore(), now: fixedReferenceTime)
        for key in ["consolidation", "feature_preference.lattice-score", "modes_config"] {
            await #expect(throws: GeniusLocusKitError.self) { try await kit.setMeta(in: handle, key: key, value: "off") }
            #expect(try await kit.estate(for: handle).meta(key: key) == nil)
        }
        try await kit.setMeta(in: handle, key: "neuronkit.dreaming.policy", value: "{}")
    }

    /// A fixture SQLite estate whose manifest holds two settings.
    private func fixture() async throws -> (URL, EstateConfiguration) {
        let directory = TestScratch.directory.appendingPathComponent("meta-fold-fail-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("estate.sqlite")
        let config = EstateConfiguration(estateID: UUID(), backend: .sqlite(url: url))
        let storage = try SQLiteStorage(configuration: config)
        let estate = try await LocusKit.Estate.create(storage: storage, owner: OwnerCredentials(ownerIdentifier: "fail"), now: fixedReferenceTime)
        try await estate.setMeta(key: "consolidation", value: "off")
        try await estate.setMeta(key: "fact_confidence_floor", value: "0.4")
        try await EstatePreferenceTable(storage: storage).ensure()
        await storage.close()
        return (url, config)
    }

    @Test("a failed table write leaves the manifest unchanged")
    func failedTableWriteKeepsManifest() async throws {
        let (url, config) = try await fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try exec("CREATE TRIGGER refuse_prefs BEFORE INSERT ON estate_preferences BEGIN SELECT RAISE(ABORT, 'refused'); END;", at: url)
        let storage = try SQLiteStorage(configuration: config)
        await #expect(throws: (any Error).self) {
            try await ManifestPreferenceFold.run(storage: storage, table: EstatePreferenceTable(storage: storage), now: fixedNow)
        }
        let manifest = try await ManifestRows.values(in: storage, matching: EstateSettingKeys.contains)
        #expect(manifest == ["consolidation": "off", "fact_confidence_floor": "0.4"])
        await storage.close()
    }

    @Test("a failed manifest removal leaves every value in the table, and the rerun finishes")
    func failedRemovalKeepsTable() async throws {
        let (url, config) = try await fixture()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try exec("CREATE TRIGGER refuse_meta BEFORE DELETE ON manifest BEGIN SELECT RAISE(ABORT, 'refused'); END;", at: url)
        var storage = try SQLiteStorage(configuration: config)
        await #expect(throws: (any Error).self) {
            try await ManifestPreferenceFold.run(storage: storage, table: EstatePreferenceTable(storage: storage), now: fixedNow)
        }
        let table = EstatePreferenceTable(storage: storage)
        #expect(try await table.setting("consolidation") == "off")
        #expect(try await table.setting("fact_confidence_floor") == "0.4")
        await storage.close()
        try exec("DROP TRIGGER refuse_meta;", at: url)
        storage = try SQLiteStorage(configuration: config)
        let rerun = try await ManifestPreferenceFold.run(storage: storage, table: EstatePreferenceTable(storage: storage), now: laterNow)
        #expect(rerun == ManifestPreferenceFold.Report(found: ["consolidation", "fact_confidence_floor"], copied: []))
        #expect(try await ManifestRows.values(in: storage, matching: EstateSettingKeys.contains).isEmpty)
        await storage.close()
    }

    @Test("a table row whose value does not read as text is kept, not written over")
    func unreadableRowIsHeld() async throws {
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        let estate = try await LocusKit.Estate.create(storage: storage, owner: OwnerCredentials(ownerIdentifier: "blob"), now: fixedReferenceTime)
        try await estate.setMeta(key: "consolidation", value: "off")
        let table = EstatePreferenceTable(storage: storage)
        try await table.ensure()
        _ = try await storage.rowStore.upsert(table: EstatePreferenceTable.tableName, values: [
            "key": .text("consolidation"), "value": .blob(Data([0x01, 0x02])), "updated_at": .text("2026-01-01T00:00:00Z")],
            conflictColumns: ["key"])
        let report = try await ManifestPreferenceFold.run(storage: storage, table: table, now: fixedNow)
        #expect(report == ManifestPreferenceFold.Report(found: ["consolidation"], copied: []))
        let rows = try await storage.rowStore.query(table: EstatePreferenceTable.tableName,
            where: .eq(Column(table: EstatePreferenceTable.tableName, name: "key"), .text("consolidation")))
        #expect(rows.first?.values["value"] == .blob(Data([0x01, 0x02])))
    }
}
