import Foundation
import GeniusLocusKit
import PersistenceKit

/// Offline 1.15→1.16: GeniusLocusKitDerivations schema v2,
/// `derivation_results.quality_rank`. Applies the derivation ladder; the
/// v1 → v2 hop adds the column as NULL on every existing result, and no result
/// is rewritten. Re-stamps the composite schema at the current sum and stamps
/// 1.16 last, so an interrupted run retries the same idempotent steps. The
/// rank of a result an acceptance pointer names is filled by the separate
/// upgrade step `GLKMigrationCatalog.backfillDerivationQualityRanks`.
public enum DerivationQualityRankMigration {
    public enum Error: Swift.Error, Sendable {
        case unsupportedFormat(EstateFormatVersion?)
    }

    public static func run(storage: any Storage, now: Date) async throws {
        let format = EstateFormatStore(storage: storage)
        let found = try await format.readIfPresent()
        if found == .v1_16 { return }
        guard found == .v1_15 else { throw Error.unsupportedFormat(found) }
        try await storage.migrate(to: DerivationStore.schemaDeclaration)
        try await storage.migrate(to: GeniusLocusKitSchema.estateSchemaDeclaration)
        try await format.stamp(.v1_16, now: now)
    }
}
