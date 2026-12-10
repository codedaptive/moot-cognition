// GeniusLocusKit+flush.swift
//
// Flushes an open in-memory estate to a durable backend; the hydrate sequence
// is described in GeniusLocusKit+openInMemory.swift.

import Foundation
import MootProductIdentity
import OSLog
import LocusKit
import PersistenceKit
import PersistenceKitReplication
import SubstrateTypes

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

public extension GeniusLocusKit {

    // MARK: - Flush convenience

    /// Flush an open in-memory estate to a durable backend.
    ///
    /// Mirrors `open(inMemory:owner:hydrateFrom:now:)`: opens both backends with the
    /// composite `GeniusLocusKitSchema.estateSchemaDeclaration` so the replication
    /// schema gate passes, then calls `StorageReplicator.flush`.
    ///
    /// The caller is responsible for ensuring the in-memory storage used by the
    /// estate was opened with the composite schema (which is the case when the
    /// estate was opened via `open(inMemory:owner:hydrateFrom:now:)`).
    ///
    /// - Parameters:
    ///   - inMemory: The in-memory storage backing an already-open estate.
    ///   - durable:  The durable storage to flush into (e.g. SQLite). May be
    ///               empty (first flush) or contain a prior snapshot (re-flush).
    ///               This method calls `durable.open(schema:)` which is idempotent.
    /// - Returns: `ReplicationCursor` with row counts and HLC watermark.
    /// - Throws: `ReplicationError` if the schema gate fails or a storage error occurs.
    func flush(
        from inMemory: any Storage,
        into durable: any Storage
    ) async throws -> ReplicationCursor {
        let schema = GeniusLocusKitSchema.estateSchemaDeclaration

        // Open the composite schema on both backends so the replication gate
        // finds "GeniusLocusKit" composite version on both sides. For inMemory this is
        // idempotent if already opened via open(inMemory:owner:hydrateFrom:now:).
        // For durable this records "GeniusLocusKit" composite version in the migrations table
        // without altering existing data tables.
        try await inMemory.open(schema: schema)
        try await durable.open(schema: schema)

        let cursor = try await StorageReplicator.flush(from: inMemory, into: durable, schema: schema)
        log.info("flush: rows=\(cursor.rowsWritten) auditEvents=\(cursor.auditEventsWritten)")
        return cursor
    }
}
