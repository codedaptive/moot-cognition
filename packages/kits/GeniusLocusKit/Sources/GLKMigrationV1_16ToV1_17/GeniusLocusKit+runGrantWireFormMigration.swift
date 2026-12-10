import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Runs the 1.16→1.17 grant wire-form hop on an estate opened for migration.
    @discardableResult
    func runGrantWireFormMigration(handle: EstateHandle, now: Date) async throws -> GrantWireFormMigration.Report {
        try await GrantWireFormMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
