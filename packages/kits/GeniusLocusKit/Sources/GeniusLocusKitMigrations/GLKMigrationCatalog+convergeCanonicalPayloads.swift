import Foundation
import GeniusLocusKit
import LocusKit
import PersistenceKit

public extension GLKMigrationCatalog {
    /// Converges the canonical payloads of an estate opened for migration to
    /// the shared format. Idempotent; see `CanonicalPayloadConvergence`.
    static func convergeCanonicalPayloads(kit: GeniusLocusKit, handle: EstateHandle) async throws
        -> CanonicalPayloadConvergenceReport {
        try await CanonicalPayloadConvergence.run(storage: try await kit.migrationStorage(for: handle))
    }
}
