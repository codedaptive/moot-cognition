import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Runs the 1.14→1.15 template-mask capsule on an estate opened for migration.
    func runTemplateMaskMigration(handle: EstateHandle, now: Date) async throws {
        try await TemplateMaskMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
