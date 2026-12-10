import Foundation
import GeniusLocusKit
import PersistenceKit

public extension GeniusLocusKit {
    /// Runs the 1.9 → 1.10 matrix-records upgrade capsule. Returns `true` when
    /// a legacy snapshot blob was found and retired (actual data migration);
    /// returns `false` for a no-op pass that only stamps the new format.
    @discardableResult
    func runMatrixRecordMigration(handle: EstateHandle, now: Date) async throws -> Bool {
        let storage = try migrationStorage(for: handle)
        return try await MatrixRecordMigration.run(storage: storage, estateID: handle.estateUUID, now: now)
    }
}
