import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GLKMigrationCatalog {
    /// Backfills the per-result quality rank of an estate opened for
    /// migration. Idempotent; see `DerivationQualityRankBackfill`.
    static func backfillDerivationQualityRanks(kit: GeniusLocusKit, handle: EstateHandle) async throws
        -> DerivationQualityRankBackfillReport {
        try await DerivationQualityRankBackfill.run(storage: try await kit.migrationStorage(for: handle))
    }
}
