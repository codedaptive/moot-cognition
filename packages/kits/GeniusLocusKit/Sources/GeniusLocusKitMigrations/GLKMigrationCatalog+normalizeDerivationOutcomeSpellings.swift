import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GLKMigrationCatalog {
    /// Rewrites the derivation outcomes of an estate opened for migration to
    /// the stored spelling. Idempotent; see `DerivationOutcomeSpellingBackfill`.
    static func normalizeDerivationOutcomeSpellings(kit: GeniusLocusKit, handle: EstateHandle) async throws
        -> DerivationOutcomeSpellingReport {
        try await DerivationOutcomeSpellingBackfill.run(storage: try await kit.migrationStorage(for: handle))
    }
}
