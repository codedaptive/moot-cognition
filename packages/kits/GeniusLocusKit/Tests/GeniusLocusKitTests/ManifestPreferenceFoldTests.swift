// ManifestPreferenceFoldTests.swift
// ManifestPreferenceFoldTests: the upgrade's manifest fold on a SQLite fixture estate.

import Foundation
import Testing
import LocusKit
import PersistenceKit
import PersistenceKitInMemory
import PersistenceKitSQLite
import SQLite3
@testable import GeniusLocusKit

@Suite("Estate settings — the upgrade's manifest fold on a fixture estate", .scratchDirectory)
struct ManifestPreferenceFoldTests {
    @Test("copies each value exactly, keeps a table value, removes the moved manifest rows, and reruns as a no-op")
    func foldsOnce() async throws {
        let directory = TestScratch.directory.appendingPathComponent("meta-fold-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = EstateConfiguration(estateID: UUID(), backend: .sqlite(url: directory.appendingPathComponent("estate.sqlite")))
        // The fixture: an estate whose manifest holds the preferences an older
        // build wrote there, one calibration key that stays, and one setting
        // the table already holds (written by this build before the upgrade).
        let old: [String: String] = [
            "fact_extraction": "off", "consolidation": "off", "contradiction_sweep": "on",
            "cross_encoder_routing": "off", "maintenance": "off", "adaptive_recall": "on",
            "fact_extractor": "apple", "chest_contradiction_candidates": "on", "chest_recall_diversity": "off",
            "fact_confidence_floor": "1e-05",
            "modes_config": #"{"coaching_calls":0,"sticky_enabled":false}"#,
            "feature_preference.fact-extraction": #"{"enabled" : false, "taskID":"fact-extraction"}"#,
            "device_execution.phone.lattice-score": "{\"deviceID\":\"phone\",\n \"taskID\":\"lattice-score\"}",
        ]
        do {
            let storage = try SQLiteStorage(configuration: config)
            let estate = try await LocusKit.Estate.create(storage: storage, owner: OwnerCredentials(ownerIdentifier: "fold"), now: fixedNow)
            for (key, value) in old { try await estate.setMeta(key: key, value: value) }
            try await estate.setMeta(key: "lane_weights", value: #"{"bm25":1.5}"#)
            try await EstatePreferenceTable(storage: storage).setSetting("maintenance", to: "on", now: fixedNow)
            await storage.close()
        }
        let storage = try SQLiteStorage(configuration: config)
        let table = EstatePreferenceTable(storage: storage)
        let first = try await ManifestPreferenceFold.run(storage: storage, table: table, now: laterNow)
        #expect(first.found == old.keys.sorted())
        #expect(first.copied == old.keys.sorted().filter { $0 != "maintenance" })
        for (key, value) in old where key != "maintenance" {
            #expect(try await table.setting(key) == value, "\(key) copied exactly")
        }
        #expect(try await table.setting("maintenance") == "on", "the table's own value is kept")
        #expect(try await stamp("maintenance", in: storage) == "2026-09-21T14:13:20Z")
        let manifest = try await ManifestRows.values(in: storage) { _ in true }
        for key in old.keys { #expect(manifest[key] == nil, "\(key) left the manifest") }
        #expect(manifest["lane_weights"] == #"{"bm25":1.5}"#, "a calibration key stays")
        #expect(manifest["estate_uuid"] != nil, "identity stays")

        let stampBefore = try await stamp("consolidation", in: storage)
        let second = try await ManifestPreferenceFold.run(
            storage: storage, table: table, now: laterNow.addingTimeInterval(600))
        #expect(second == ManifestPreferenceFold.Report(found: [], copied: []))
        #expect(try await stamp("consolidation", in: storage) == stampBefore, "the second run writes nothing")
        await storage.close()
    }

    @Test("an estate with nothing to fold writes nothing, not even the table")
    func nothingToFold() async throws {
        let storage = InMemoryStorage(configuration: EstateConfiguration(estateID: UUID(), backend: .inMemory))
        _ = try await LocusKit.Estate.create(storage: storage, owner: OwnerCredentials(ownerIdentifier: "empty"), now: fixedNow)
        let table = EstatePreferenceTable(storage: storage)
        #expect(try await ManifestPreferenceFold.run(storage: storage, table: table, now: fixedNow)
                == ManifestPreferenceFold.Report(found: [], copied: []))
        #expect(try await table.exists() == false)
    }
}
