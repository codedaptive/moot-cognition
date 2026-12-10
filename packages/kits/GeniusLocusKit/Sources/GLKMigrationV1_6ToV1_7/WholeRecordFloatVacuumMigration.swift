// Over 150 lines: one function (runWholeRecordFloatVacuumMigration) under the capsule's header; splitting its body would be a logic change.
// GLK estate-format 1.6 → 1.7 migration capsule.
//
// The whole-record dense float lane is not in the default build
// (GENIUSLOCUSKIT_SPEC 3.6.0). A populated estate carries the rows the lane
// wrote: one `vectors` row of kind 1 (a float32 payload at vector_index 1)
// per indexed unit and model, and `hnsw_graph` rows for the float lane's
// approximate index. Nothing in the default build reads either.
// `reconcileConfiguredProviders` would re-create the CorpusKit representation
// claim on vector_index 1 without this capsule.
//
// What the capsule does (SYNAPSEKIT_SPEC `reclaimWholeRecordFloatRows`;
// GENIUSLOCUSKIT_SPEC I-26):
//   1. Delete every `vectors` row of kind 1 and every `hnsw_graph` row, then
//      rebuild the resident binary index and the `.vec` sidecar from the
//      surviving rows so the sidecar's live count and generation match the
//      serving table. Kind 0 (binary fingerprints) and kind 2 (Arctic spans)
//      are never touched.
//   2. Release the CorpusKit consumer's representation claims on
//      vector_index 1 so the engine's reconcile, whose default-build lane
//      list is `[0]`, finds its claims equal to its desires and re-creates
//      nothing.
//   3. Stamp the estate format v1_7.
//
// The whole-record float lane is live, and an audition
// estate whose manifest names a whole-record provider (an `embedding_provider`
// value that is present, non-empty and not the span encoder) keeps its rows:
// the capsule stamps v1_7 without deleting anything, so the format still
// records that the vacuum decision was taken once. Every other estate is
// vacuumed under either build.
//
// Placement in the chain: LAST. The 1.5 → 1.6 capsule stamps v1_6 before this
// one runs, so a crash mid-chain never leaves an estate stamped v1_7 with an
// older capsule's work undone. `GLKMigrationCatalog.prepare` calls
// `runWholeRecordFloatVacuumMigration` after the 1.5 → 1.6 stamp and before
// `wireSubstores`, which is where the engine would otherwise reconcile its
// claims over the rows.
//
// Idempotent: a vacuumed estate deletes nothing, releases nothing and
// rewrites an identical sidecar; the stamp is a no-op at v1_7. A new
// estate is stamped current by provision or the catalog's
// `createCurrentLayout` without running the capsule, and is born without the
// rows.
//
// Enabled by the MigrationV1_6ToV1_7 trait and every MigrationFloor trait
// and the GLK_MIGRATION_V1_6_TO_V1_7 compile-time define.
//
import CorpusKit
import Foundation
import MootProductIdentity
import GeniusLocusKit
import PersistenceKit
import SynapseKit
import os.log

private let log = Logger(
    subsystem: MootProductIdentity.Logging.subsystem,
    category: "GeniusLocusKit"
)

public extension GeniusLocusKit {

    /// Run the GLK 1.6 → 1.7 whole-record float vacuum migration for an
    /// estate.
    ///
    /// Deletes the whole-record float rows (`vectors` kind 1) and the
    /// `hnsw_graph` rows, rebuilds the binary sidecar from the surviving rows,
    /// releases the CorpusKit claims on vector_index 1, then stamps the
    /// estate format v1_7. Safe to call on any estate at v1_6 or later: a
    /// vacuumed estate deletes nothing and the stamp is a no-op at v1_7.
    ///
    /// - Parameters:
    ///   - handle: The estate handle for the storage to migrate.
    ///   - now: Wall-clock instant for the format stamp row.
    /// - Returns: The row and claim counts and the stamped format.
    @discardableResult
    func runWholeRecordFloatVacuumMigration(
        handle: EstateHandle,
        now: Date
    ) async throws -> WholeRecordFloatVacuumMigrationReport {
        let storage: any Storage
        do { storage = try migrationStorage(for: handle) }
        catch {
            throw WholeRecordFloatVacuumMigrationError.storageUnavailable(
                reason: "no storage registered for estate: \(error)")
        }

        // The audition build: an estate provisioned with a whole-record
        // provider keeps its float rows. The span encoder is a rerank stage,
        // never a whole-record provider, so "encoder" vacuums like the
        // default ensemble does.
        if let provisioned = try? await provisionedEmbeddingProvider(for: handle),
           !provisioned.isEmpty, provisioned != Self.encoderProviderID {
            do {
                try await EstateFormatStore(storage: storage).stamp(.v1_7, now: now)
            } catch {
                throw WholeRecordFloatVacuumMigrationError.stampFailed(reason: "\(error)")
            }
            log.info("GLK 1.6→1.7 migration: whole-record provider \(provisioned, privacy: .public) named in the manifest; float rows kept")
            return WholeRecordFloatVacuumMigrationReport(
                floatRows: 0, graphRows: 0, claimsReleased: 0, vacuumed: false, format: .v1_7)
        }

        // Step 1: the rows and the sidecar. The store is the estate storage's
        // one VectorStore (SYNAPSEKIT_SPEC § 11), looked up on the storage
        // object the coordinator registered for this estate, with the
        // conventional sidecar path so the rebuild rewrites the file `serve`
        // will load. A live store on that storage opened with a different
        // sidecar refuses the lookup and the capsule fails with
        // `vacuumFailed` before any row is deleted. Both SynapseKit
        // declarations are brought to their current ladder position first
        // (SYNAPSEKIT_SPEC I-10: the ledger preparation before every
        // migrate), so an estate that never registered the vector tier or the
        // claims ledger gains the tables empty rather than failing the delete.
        guard let sharedStorage = storage as? any Storage & AnyObject else {
            throw WholeRecordFloatVacuumMigrationError.vacuumFailed(
                reason: "estate storage is not a class instance; it has no shared VectorStore")
        }
        let floatRows: Int
        let graphRows: Int
        do {
            try await VectorStore.prepareSchemaLedger(storage: storage)
            try await storage.migrate(to: VectorStore.schemaDeclaration)
            try await VectorRepresentationClaims.prepareSchemaLedger(storage: storage)
            try await storage.migrate(to: VectorRepresentationClaims.schemaDeclaration)
            let vectors = try VectorStore.shared(
                for: sharedStorage, sidecarURL: VectorStore.defaultSidecarURL(for: storage))
            (floatRows, graphRows) = try await vectors.reclaimWholeRecordFloatRows()
        } catch {
            throw WholeRecordFloatVacuumMigrationError.vacuumFailed(reason: "\(error)")
        }

        // Step 2: the representation claim on the float lane.
        var claimsReleased = 0
        do {
            let claims = VectorRepresentationClaims(storage: storage)
            for key in try await claims.claims(consumer: CorpusContentEngine.claimsConsumer)
            where key.vectorIndex == 1 {
                try await claims.releaseClaim(consumer: CorpusContentEngine.claimsConsumer, key: key)
                claimsReleased += 1
            }
        } catch {
            throw WholeRecordFloatVacuumMigrationError.claimReleaseFailed(reason: "\(error)")
        }

        do {
            try await EstateFormatStore(storage: storage).stamp(.v1_7, now: now)
        } catch {
            throw WholeRecordFloatVacuumMigrationError.stampFailed(reason: "\(error)")
        }
        log.info("GLK 1.6→1.7 migration complete (\(floatRows, privacy: .public) float rows, \(graphRows, privacy: .public) graph rows, \(claimsReleased, privacy: .public) claims released)")
        return WholeRecordFloatVacuumMigrationReport(
            floatRows: floatRows, graphRows: graphRows, claimsReleased: claimsReleased,
            vacuumed: true, format: .v1_7)
    }
}
