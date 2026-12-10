import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

/// Offline 1.13→1.14: persist protocol membership and admit worker coordination.
/// A marker is recovered only from an existing binding with a verified result
/// envelope and matching source/work identity. Unbound legacy facts stay NULL.
public enum DerivationCoordinationMigration {
    public enum Error: Swift.Error, Sendable {
        case unsupportedFormat(EstateFormatVersion?)
        case inconsistentBinding(String)
    }

    public static func run(storage: any Storage, now: Date) async throws {
        let format = EstateFormatStore(storage: storage)
        let found = try await format.readIfPresent()
        if found == .v1_14 { return }
        guard found == .v1_13 else { throw Error.unsupportedFormat(found) }
        try await storage.migrate(to: LocusKitSchema.schema)
        try await storage.migrate(to: PreferredWorkerStore.schemaDeclaration)
        try await declareBindingsAndResults(on: storage)
        let rows = storage.rowStore
        let bindings = try await rows.query(table: "fact_derivation_bindings", where: nil,
            orderBy: [], limit: nil, offset: nil)
        var recovered: [(String, String)] = []
        for binding in bindings {
            guard case let .text(factID)? = binding["id"],
                  case let .text(resultID)? = binding["result_id"], !resultID.isEmpty else {
                throw Error.inconsistentBinding("missing binding identity")
            }
            guard let fact = try await row("kg_facts", factID, rows) else { continue }
            guard let resultRow = try await row("derivation_results", resultID, rows),
                  case let .blob(bytes)? = resultRow["envelope"] else {
                throw Error.inconsistentBinding(factID)
            }
            let result = try JSONDecoder().decode(DerivationResult.self, from: bytes)
            let workDigest = try result.workKey.digest()
            let revisionDigest = try result.workKey.sourceRevision.digest()
            guard try result.validatesIdentity(), result.resultID == resultID,
                  resultRow["result_digest"] == .text(result.resultDigest),
                  resultRow["work_key_digest"] == .text(workDigest),
                  binding["work_key_digest"] == .text(workDigest),
                  binding["source_revision_digest"] == .text(revisionDigest),
                  fact["sourceDrawerID"] == .text(result.workKey.sourceRevision.sourceID),
                  resultRow["source_id"] == fact["sourceDrawerID"],
                  fact["sourceDigest"] == .text(result.workKey.sourceRevision.contentDigest),
                  binding["content_kind"].map({ value in
                      if case let .int(kind) = value { return result.workKey.sourceRevision.contextRevision == "content-kind:\(kind)" }
                      return false
                  }) == true else { throw Error.inconsistentBinding(factID) }
            if let marker = fact["derivation_result_id"], marker != .null, marker != .text(resultID) {
                throw Error.inconsistentBinding(factID)
            }
            recovered.append((factID, resultID))
        }
        // Validate the entire binding set before changing any fact. The format
        // stamp is last; interruption before it retries the same exact markers.
        // One transaction block: every marker lands or none does. Writes go
        // through the block's own handle, which holds on every backend; other
        // tasks' writes wait for the block to end (PERSISTENCEKIT_SPEC B-2a).
        try await storage.transaction { [recovered] txn in
            for (factID, resultID) in recovered {
                _ = try await txn.rowStore.update(table: "kg_facts", values: ["derivation_result_id": .text(resultID)],
                    where: .eq(Column(table: "kg_facts", name: "id"), .text(factID)))
            }
        }
        try await storage.migrate(to: GeniusLocusKitSchema.estateSchemaDeclaration)
        try await format.stamp(.v1_14, now: now)
    }

    /// Register, with `openExisting` (no DDL, no write), the declarations of
    /// the binding and derivation result tables this capsule reads, so the reads
    /// are declared on this storage instance, a reopened one included (S-205
    /// item 5). An estate whose derivation and binding kits are both recorded
    /// registers each at the version its ledger holds: the derivations ledger
    /// is v1 on an estate a 1.13 build provisioned (the live v2 declaration
    /// fails that ledger gate), or current when an earlier capsule in this
    /// chain installed it. An estate whose tables the 1.13 composite alone
    /// created registers that frozen composite at its recorded version (the built-in
    /// one when none is recorded), less the LocusKit tables LocusKit's migrate above already declared.
    private static func declareBindingsAndResults(on storage: any Storage) async throws {
        let derivations = try await storage.currentSchemaVersion(for: DerivationStore.schemaDeclaration.kitID)
        let bindings = try await storage.currentSchemaVersion(for: FactDerivationBindingStore.schemaDeclaration.kitID)
        if derivations > 0 && bindings > 0 {
            try await storage.openExisting(schema: derivations == DerivationStore.schemaDeclaration.version
                ? DerivationStore.schemaDeclaration : GeniusLocusKitSchema.derivationsV1Declaration)
            try await storage.openExisting(schema: FactDerivationBindingStore.schemaDeclaration)
            return
        }
        let frozen = GeniusLocusKitSchema.preP14EstateSchemaDeclaration
        let locusNames = Set(LocusKitSchema.schema.tables.map(\.name))
        let recorded = try await storage.currentSchemaVersion(for: frozen.kitID)
        // With no composite ledger, declaring `frozen.version` keeps openExisting
        // refusing the estate ("frozen schema requires migration").
        try await storage.openExisting(schema: SchemaDeclaration(kitID: frozen.kitID,
            version: recorded == 0 ? frozen.version : recorded,
            tables: frozen.tables.filter { !locusNames.contains($0.name) },
            indices: frozen.indices.filter { !locusNames.contains($0.table) }))
    }

    private static func row(_ table: String, _ id: String, _ rows: any RowStore) async throws -> StorageRow? {
        try await rows.query(table: table, where: .eq(Column(table: table, name: "id"), .text(id)),
            orderBy: [], limit: 1, offset: nil).first
    }
}
