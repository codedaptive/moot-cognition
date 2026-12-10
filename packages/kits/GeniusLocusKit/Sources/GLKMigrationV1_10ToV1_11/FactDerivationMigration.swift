import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

/// Offline 1.10 to 1.11 schema transition. No historical fact rows are bound:
/// pre-protocol facts keep their original visibility and provenance.
public enum FactDerivationMigration {
    public enum Error: Swift.Error, Sendable {
        case unsupportedFormat(EstateFormatVersion?)
        case incompleteSchema
    }

    public static func run(storage: any Storage, now: Date) async throws {
        let format = EstateFormatStore(storage: storage)
        let found = try await format.readIfPresent()
        if found == .v1_11 { return }
        guard found == .v1_10 else { throw Error.unsupportedFormat(found) }

        // PersistenceKit owns these atomic schema steps and their version ledger.
        // Retrying after a failed step is safe; the format stamp is last.
        try await storage.migrate(to: DerivationStore.schemaDeclaration)
        try await storage.migrate(to: FactDerivationBindingStore.schemaDeclaration)
        try await storage.migrate(to: GeniusLocusKitSchema.historicalMigrationDeclaration(
            GeniusLocusKitSchema.preP06EstateSchemaDeclaration))
        guard try await storage.currentSchemaVersion(for: DerivationStore.schemaDeclaration.kitID) >= DerivationStore.schemaDeclaration.version,
              try await storage.currentSchemaVersion(for: FactDerivationBindingStore.schemaDeclaration.kitID) >= FactDerivationBindingStore.schemaDeclaration.version else {
            throw Error.incompleteSchema
        }
        // Queries prove all four physical tables are available before serving.
        _ = try await storage.rowStore.count(table: "derivation_results", where: nil)
        _ = try await storage.rowStore.count(table: "derivation_result_parts", where: nil)
        _ = try await storage.rowStore.count(table: "derivation_acceptance", where: nil)
        _ = try await storage.rowStore.count(table: "fact_derivation_bindings", where: nil)
        try await format.stamp(.v1_11, now: now)
    }
}
