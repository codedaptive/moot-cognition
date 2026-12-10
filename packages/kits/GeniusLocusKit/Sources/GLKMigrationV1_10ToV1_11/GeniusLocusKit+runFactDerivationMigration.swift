import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    func runFactDerivationMigration(handle: EstateHandle, now: Date) async throws {
        try await FactDerivationMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
