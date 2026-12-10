import Foundation
import CorpusKit
import GeniusLocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Runs the 1.17→1.18 tombstone shared-rows hop on an estate opened for migration.
    @discardableResult
    func runTombstoneSharedRowsMigration(handle: EstateHandle, now: Date) async throws -> TombstoneSharedRowsMigration.Report {
        try await TombstoneSharedRowsMigration.run(storage: try migrationStorage(for: handle), now: now)
    }
}
