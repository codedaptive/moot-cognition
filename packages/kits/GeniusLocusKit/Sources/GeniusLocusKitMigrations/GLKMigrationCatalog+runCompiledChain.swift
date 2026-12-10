// Over 150 lines: runCompiledChain(kit:handle:from:now:) is one function; splitting its body would be a logic change.
import GeniusLocusKit
#if GLK_MIGRATION_V1_18_TO_V1_19
import GLKMigrationV1_18ToV1_19
#endif
#if GLK_MIGRATION_V1_17_TO_V1_18
import GLKMigrationV1_17ToV1_18
#endif
#if GLK_MIGRATION_V1_16_TO_V1_17
import GLKMigrationV1_16ToV1_17
#endif
#if GLK_MIGRATION_V1_15_TO_V1_16
import GLKMigrationV1_15ToV1_16
#endif
#if GLK_MIGRATION_V1_14_TO_V1_15
import GLKMigrationV1_14ToV1_15
#endif
#if GLK_MIGRATION_V1_13_TO_V1_14
import GLKMigrationV1_13ToV1_14
#endif
#if GLK_MIGRATION_V1_12_TO_V1_13
import GLKMigrationV1_12ToV1_13
#endif
#if GLK_MIGRATION_V1_11_TO_V1_12
import GLKMigrationV1_11ToV1_12
#endif

#if GLK_MIGRATION_V1_10_TO_V1_11
import GLKMigrationV1_10ToV1_11
#endif
#if GLK_MIGRATION_V1_9_TO_V1_10
import GLKMigrationV1_9ToV1_10
#endif

#if GLK_MIGRATION_V1_0_TO_V1_1
import GLKMigrationV1_0ToV1_1
#endif

#if GLK_MIGRATION_V1_4_TO_V1_5
import GLKMigrationV1_4ToV1_5
#endif

#if GLK_MIGRATION_V1_5_TO_V1_6
import GLKMigrationV1_5ToV1_6
#endif

#if GLK_MIGRATION_V1_6_TO_V1_7
import GLKMigrationV1_6ToV1_7
#endif

#if GLK_MIGRATION_V1_7_TO_V1_8
import GLKMigrationV1_7ToV1_8
#endif

#if GLK_MIGRATION_V1_8_TO_V1_9
import GLKMigrationV1_8ToV1_9
#endif

#if GLK_MIGRATION_APP_CONTAINER_TO_CATALOG
import GLKMigrationAppContainerToCatalog
#endif

import Foundation
import LocusKit
import CorpusKitProviders

extension GLKMigrationCatalog {
    /// Run the compiled capsules from `found` to the current format as one
    /// contiguous chain, in the order of the body. The `found <` tests select
    /// the capsules that run. Stamps 1.1 through 1.4 run the same chain from
    /// 1.4 -> 1.5 onward, because no capsule separates them: the 1.1 -> 1.2
    /// column is added by CorpusKit's own ladder at open, schema v19 has no
    /// 1.2 -> 1.3 column, and the 1.3 -> 1.4 setting belongs to the retired
    /// index composition policy. A 1.0 estate also runs the 1.0 -> 1.1
    /// capsule, ahead of the 1.4 -> 1.5 stamp. The 1.4 -> 1.5 ledger rewrite
    /// runs before every older capsule, because the 1.0 -> 1.1 capsule opens
    /// the vector store and its ladder must find its row under the new id.
    /// The 1.17 -> 1.18 tombstone shared-rows hop runs for a stamp below 1.18;
    /// the 1.18 -> 1.19 posture-declaration stamp hop follows it and is the last
    /// write of the chain. A build that compiles no chain reaching the current
    /// format cannot serve a historical estate at all.
    static func runCompiledChain(
        kit: GeniusLocusKit,
        handle: EstateHandle,
        from found: EstateFormatVersion,
        now: Date
    ) async throws -> GLKMigrationPreparation {
        #if GLK_MIGRATION_V1_18_TO_V1_19
        var migrated = false
        var migrationState: String? = nil
        #if GLK_MIGRATION_V1_10_TO_V1_11
        if found < .v1_11 {
        #if GLK_MIGRATION_V1_9_TO_V1_10
        if found < .v1_10 {
        #if GLK_MIGRATION_V1_8_TO_V1_9
        #if GLK_MIGRATION_V1_7_TO_V1_8
        #if GLK_MIGRATION_V1_6_TO_V1_7
        #if GLK_MIGRATION_V1_5_TO_V1_6
        #if GLK_MIGRATION_V1_4_TO_V1_5
        // Step 1 of the 1.4 -> 1.5 capsule, ahead of the chain: move the
        // vector tier's ledger rows to their SynapseKit ids so no capsule
        // below, and no store wired after this call, opens under the old id
        // and replays the vector ladder (I-24). Idempotent; stamps nothing.
        _ = try await kit.rewriteStorageLedgerKitIDs(handle: handle)
        #if GLK_MIGRATION_V1_0_TO_V1_1
        if found < .v1_1 {
            // The shared-content migration moves the legacy `chunks` copy lane
            // onto the shared-content layout and stamps v1_1 at the end of its
            // chain. The retired distilled-view rows of a 1.0 estate are
            // ordinary drawer rows to it; schema v19 carries no distilled
            // columns, so nothing rewrites them here.
            let report = try await kit.runSharedContentMigration(handle: handle, now: now)
            migrated = report.legacyChunkCount > 0
            migrationState = report.state.rawValue
        }
        #endif
        // Step 2 of the 1.4 -> 1.5 capsule: the rewrite again (a no-op after
        // the call at the top of the chain) and the v1_5 stamp, written only
        // after every older capsule has stamped its own format.
        if found < .v1_5 { try await kit.runStorageLedgerKitIDMigration(handle: handle, now: now) }
        #endif
        // The 1.5 -> 1.6 capsule: replay CorpusKit's checkpoint ladder (v4
        // drops corpus_index_state.composition_policy) and write the v1_6
        // stamp (I-25).
        if found < .v1_6 { try await kit.runIndexCompositionColumnDropMigration(handle: handle, now: now) }
        #endif
        // The 1.6 -> 1.7 capsule: vacuum the whole-record float rows and the
        // hnsw_graph rows, rebuild the binary sidecar, release the float
        // representation claim and write the v1_7 stamp (I-26).
        if found < .v1_7 {
            try await kit.runWholeRecordFloatVacuumMigration(handle: handle, now: now)
        }
        #endif
        // The 1.7 -> 1.8 capsule: seed `fact_extraction = "off"` when absent
        // and write the v1_8 stamp (I-27).
        if found < .v1_8 {
            try await kit.runFactExtractionSettingMigration(handle: handle, now: now)
        }
        #endif
        // The 1.8 -> 1.9 capsule: seed the five remaining preferences "on"
        // when absent, create recall_ratings and write the v1_9 stamp (I-28).
        if found < .v1_9 { try await kit.runPreferenceSeedMigration(handle: handle, now: now) }
        #endif
        // A no-op pass (no legacy snapshot blob, no serving generation to
        // rebuild) stamps the new format without migrating data; migrated stays
        // false so callers can distinguish a format bump from a real conversion.
        let matrixMigrated = try await kit.runMatrixRecordMigration(handle: handle, now: now)
        if matrixMigrated {
            migrated = true
            migrationState = "complete"
        }
        }
        #else
        if found < .v1_10 {
            throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current)
        }
        #endif
        try await kit.runFactDerivationMigration(handle: handle, now: now)
        }
        #else
        if found < .v1_11 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        #if GLK_MIGRATION_V1_11_TO_V1_12
        if found < .v1_12 { try await kit.runWingLexiconMigration(handle: handle, now: now) }
        #else
        if found < .v1_12 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        #if GLK_MIGRATION_V1_12_TO_V1_13
        if found < .v1_13 { try await kit.runFactCanonicalValueMigration(handle: handle, now: now) }
        #else
        if found < .v1_13 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        #if GLK_MIGRATION_V1_13_TO_V1_14
        if found < .v1_14 { try await kit.runDerivationCoordinationMigration(handle: handle, now: now) }
        #else
        if found < .v1_14 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        // The 1.14 -> 1.15 template-mask capsule (ADR-037) applies LocusKit
        // v22, re-stamps the composite and stamps 1.15.
        #if GLK_MIGRATION_V1_14_TO_V1_15
        if found < .v1_15 { try await kit.runTemplateMaskMigration(handle: handle, now: now) }
        #else
        if found < .v1_15 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        // The 1.15 -> 1.16 derivation quality rank capsule applies
        // GeniusLocusKitDerivations v2, re-stamps the composite and stamps 1.16.
        #if GLK_MIGRATION_V1_15_TO_V1_16
        if found < .v1_16 { try await kit.runDerivationQualityRankMigration(handle: handle, now: now) }
        #else
        if found < .v1_16 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        // The 1.16 -> 1.17 grant wire-form hop rewrites every legacy grants
        // scope_json / lifetime_json to the type-tagged form and stamps 1.17.
        var grantUnreadableIDs: [String] = []
        #if GLK_MIGRATION_V1_16_TO_V1_17
        if found < .v1_17 {
            grantUnreadableIDs = try await kit.runGrantWireFormMigration(handle: handle, now: now).unreadableIDs
        }
        #else
        if found < .v1_17 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        // The 1.17 -> 1.18 tombstone shared-rows hop: every CorpusKit tombstone
        // without bit 16 gains it, so CorpusKit's release sweep deletes the
        // shared-family rows it kept, and it stamps 1.18. It runs only for a
        // stamp below 1.18: a 1.18 estate has nothing for it to do and goes
        // straight to the stamp hop below.
        #if GLK_MIGRATION_V1_17_TO_V1_18
        if found < .v1_18 {
            try await kit.runTombstoneSharedRowsMigration(handle: handle, now: now)
            // The schema capsules preserve legacy facts; they do not backfill a
            // typed value until a later accepted publication writes one.
            migrated = true
        }
        #else
        if found < .v1_18 { throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current) }
        #endif
        // The 1.18 -> 1.19 posture-declaration stamp hop is the last write of
        // the chain: it stamps 1.19 and writes no data, so a 1.18 estate reports
        // migrated false. The hops above have raised every lower stamp to 1.18.
        try await kit.runPostureDeclarationStampMigration(handle: handle, now: now)
        // The chain leaves every source-store kit at its current version; attach
        // them all (no DDL, no write) for the post-prepare passes that follow.
        try await GeniusLocusKitSchema.attachRecordedSourceStoreDeclarations(
            on: try await kit.migrationStorage(for: handle))
        return GLKMigrationPreparation(
            format: .current,
            migrated: migrated,
            migrationState: migrationState,
            grantUnreadableIDs: grantUnreadableIDs)
        #else
        // No compiled chain reaches the current format, so a historical estate
        // cannot be served by this build.
        throw GLKMigrationCatalogError.noHistoricalMigrationsCompiled(current: .current)
        #endif
    }
}
