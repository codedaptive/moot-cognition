import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    func runDerivationCoordinationMigration(handle: EstateHandle, now: Date) async throws {
        try await DerivationCoordinationMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
