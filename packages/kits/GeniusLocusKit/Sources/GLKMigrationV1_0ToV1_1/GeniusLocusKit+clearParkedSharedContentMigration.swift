// GeniusLocusKit+clearParkedSharedContentMigration.swift

import CorpusKit
import CorpusKitProviders
import Foundation
import MootProductIdentity
import GeniusLocusKit
import LocusKit
import OSLog
import PersistenceKit
import SynapseKit

public extension GeniusLocusKit {
    /// Clear a parked migration, allowing the next call to
    /// `runSharedContentMigration` to attempt the migration again.
    ///
    /// Call this after diagnosing and resolving the root cause of the repeated
    /// failure (e.g., freeing disk space, upgrading the binary to a version
    /// that addresses the failure class, or removing the offending content).
    /// Clearing without resolving the underlying cause will result in the
    /// migration re-parking after another three identical failures.
    ///
    /// Note: a binary version change also clears the park automatically — see
    /// `sharedContentMigrationVersion`. Explicit clear is the operator path for
    /// cases where the fix does not change the binary version token.
    func clearParkedSharedContentMigration(
        handle: EstateHandle, now: Date
    ) async throws {
        guard let storage = try? migrationStorage(for: handle) else { return }
        try await storage.migrate(to: SharedContentMigrationStore.schemaDeclaration)
        let store = SharedContentMigrationStore(storage: storage)
        guard var record = try await store.load() else { return }
        guard record.circuitBreaker?.parkedAt != nil else { return }
        record.circuitBreaker = nil
        try await store.save(record, now: now)
        migrationLog.notice(
            "shared-content migration park cleared for estate \(handle.estateUUID, privacy: .public)")
    }
}
