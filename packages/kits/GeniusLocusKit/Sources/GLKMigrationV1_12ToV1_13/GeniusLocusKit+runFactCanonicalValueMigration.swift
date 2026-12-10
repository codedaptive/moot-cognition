import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    func runFactCanonicalValueMigration(handle: EstateHandle, now: Date) async throws {
        try await FactCanonicalValueMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
