import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Runs the 1.15→1.16 derivation quality rank capsule on an estate opened for migration.
    func runDerivationQualityRankMigration(handle: EstateHandle, now: Date) async throws {
        try await DerivationQualityRankMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
