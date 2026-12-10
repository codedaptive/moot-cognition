// SharedContentMigrationDetection.swift

import CorpusKit
import CorpusKitProviders
import Foundation
import MootProductIdentity
import GeniusLocusKit
import LocusKit
import OSLog
import PersistenceKit
import SynapseKit

// MARK: - Detection

public enum SharedContentMigrationDetection {
    /// Probe the storage for the legacy copy lane. Fresh post-cutover
    /// estates never create `chunks`, so a present table IS the legacy
    /// mark; `corpus_metadata` distinguishes the v3-era layout from the
    /// v2/v7 era. Structural probes — never a version literal.
    public static func detectLegacyLayout(storage: any Storage) async throws -> String? {
        let legacyVersion = try await storage.currentSchemaVersion(for: "CorpusKit")
        do { _ = try await storage.rowStore.count(table: "chunks", where: nil) }
        catch {
            // No legacy schema registration and no chunks table is the fresh
            // shape. Once a legacy version is registered, an unreadable/missing
            // table is corruption and must not be reclassified as fresh.
            if legacyVersion == 0 { return nil }
            throw error
        }
        do {
            _ = try await storage.rowStore.count(table: "corpus_metadata", where: nil)
            return "legacy-chunks+metadata"
        } catch {
            // BundleStore v1/v2 legitimately predates corpus_metadata. v3+
            // declares it, so an error at that version is not absence.
            if legacyVersion < 3 { return "legacy-chunks" }
            throw error
        }
    }
}
