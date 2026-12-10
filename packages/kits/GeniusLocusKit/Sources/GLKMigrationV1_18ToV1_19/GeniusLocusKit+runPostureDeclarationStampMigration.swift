import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Runs the 1.18→1.19 posture-declaration stamp hop on an estate opened for migration.
    @discardableResult
    func runPostureDeclarationStampMigration(handle: EstateHandle, now: Date) async throws -> PostureDeclarationStampMigration.Report {
        try await PostureDeclarationStampMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
