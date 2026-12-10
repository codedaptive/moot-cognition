// GeniusLocusKit+openInMemory.swift
//
// Over 150 lines: open(inMemory:owner:hydrateFrom:now:) is one function, and this header is its hydrate sequence.
// rebuildDerivedAccelerators and flush sit in GeniusLocusKit+rebuildDerivedAccelerators.swift and
// GeniusLocusKit+flush.swift.
//
//
// GLK-level hydrate-on-launch integration.
//
// Wires `StorageReplicator.hydrate` into the GeniusLocusKit startup sequence
// so an in-memory estate can be fully reconstructed from a durable (SQLite)
// backend on launch. Also exposes a standalone `hydrate(handle:from:)` verb
// for warming an already-open in-memory estate from a durable one.
//
// HYDRATE SEQUENCE:
//
//   1. Schema open    — open both inMemory and durable with the composite
//                       GeniusLocusKitSchema.estateSchemaDeclaration.
//                       This registers "GeniusLocusKit" composite version in both backends so
//                       the replication schema gate (which checks per-kitID version)
//                       passes. For inMemory this creates all schema-declared tables blank.
//                       For durable this is idempotent (CREATE TABLE IF NOT EXISTS).
//   2. Row snapshot   — StorageReplicator.hydrate copies all schema.tables
//                       rows (including tombstones and append-only rows, and the
//                       matrix record tables the composite declares)
//                       verbatim from durable into in-memory. Generated columns
//                       are excluded from the write; the destination recomputes.
//                       It also copies _storagekit_audit events (separate from
//                       schema.tables) via the AuditLog protocol path. The audit
//                       events are the input the matrix refresh replays.
//   3. Estate open    — LocusKit.Estate.open runs against the now-populated
//                       in-memory backend. The estate reads the manifest that was
//                       copied in step 2; no second write to the manifest is needed.
//   4. Audit replay   — inside the matrix refresh (MatrixRefreshWorker.request),
//                       not as a GLK-level feed. The worker pages through
//                       `_storagekit_audit` and bridges each event through
//                       AuditBridge into a transient UnifiedAuditLog that exists
//                       only for that refresh. No GLK-level audit log is kept.
//   5. Matrix tier    — the worker loads the persisted active matrix generation
//                       and folds the replayed log forward into it with
//                       incrementalUpdate (a full rebuild, MatrixTier.fullRebuild,
//                       when no generation exists). It then recomputes the decayed
//                       C and T. Unless the refresh is frozen, the result is staged
//                       and published as a new generation.
//   Registration      — the resulting tier is installed for the handle
//                       (`matrixTiers[handle]`) so RecallDirector scoring is live
//                       from the first recall. The vector sidecar is flushed here.
//
// The ANN/HNSW index does NOT need an explicit rebuild step: SynapseKit uses
// an O(N) in-process Hamming scan per query. The first query after hydrate
// operates on the hydrated `vectors` table rows with zero additional setup.
//
// WHY rows-then-Estate-open ordering: Estate.open reads the manifest from the
// storage backend to derive the estate UUID and zoom window. If open runs
// before the row-snapshot is present the manifest is absent and open fails.
// The hydrate must complete before open.
//
// Surface and schema gate: GENIUSLOCUSKIT_INTERFACE,
// "Swift/Rust Concordance: hydrate-on-launch".

import Foundation
import MootProductIdentity
import OSLog
import LocusKit
import PersistenceKit
import PersistenceKitReplication
import SubstrateTypes

private let log = Logger(subsystem: MootProductIdentity.Logging.subsystem, category: "GeniusLocusKit")

// MARK: - Hydrate-on-open API

public extension GeniusLocusKit {

    /// Open an estate by hydrating a fresh in-memory storage from a durable backend.
    ///
    /// This is the primary launch-time API for a GLK estate whose working state
    /// lives in an in-memory backend (fast reads, no disk I/O during session) but
    /// whose ground truth is persisted in a durable (SQLite) backend.
    ///
    /// The method performs the full hydrate sequence in order:
    ///
    ///   1. Schema open: open both `inMemory` and `durable` with the composite
    ///      `GeniusLocusKitSchema.estateSchemaDeclaration`. Both backends must
    ///      recognise the GLK composite kitID so the replication schema gate passes.
    ///      For `inMemory` this creates all schema-declared tables (blank, ready for hydration).
    ///      For `durable` this is idempotent — CREATE TABLE IF NOT EXISTS and a new
    ///      migration-version record for "GeniusLocusKit" (the data tables already
    ///      exist from prior LocusKit/SynapseKit/CorpusKit opens).
    ///   2. Hydrate: copy all schema-declared tables + audit events from
    ///      `durable` into `inMemory` via `StorageReplicator.hydrate`.
    ///   3. Open: run `LocusKit.Estate.open` against the now-populated `inMemory`
    ///      backend. The manifest is already present after step 2.
    ///   4. Audit replay: the matrix refresh replays `_storagekit_audit` through
    ///      `AuditBridge` into a transient `UnifiedAuditLog`, held only for that
    ///      refresh. No GLK-level audit log is kept.
    ///   5. Matrix tier: load the persisted active matrix generation and fold the
    ///      replayed log into it (a full rebuild when no generation exists), then
    ///      recompute the decayed C and T. Unless frozen, publish the result as a
    ///      new generation.
    ///   Registration: install the tier so RecallDirector scoring is active from
    ///   the first recall.
    ///
    /// - Parameters:
    ///   - inMemory:   A freshly-constructed in-memory storage instance. This
    ///                 method opens it with the composite schema before hydrating.
    ///                 Typically `PersistenceKitInMemory.InMemoryStorage`.
    ///   - owner:      Credentials forwarded to `LocusKit.Estate.open`.
    ///   - durable:    An already-open durable storage (e.g. SQLite). This method
    ///                 calls `durable.open(schema: GeniusLocusKitSchema.estateSchemaDeclaration)`
    ///                 to register the GLK composite version in the migrations table.
    ///                 This is idempotent — the data tables already exist; only the
    ///                 migration version record for "GeniusLocusKit" is added if absent.
    ///   - now:        Generation timestamp and clock for time-dependent matrix decay.
    /// - Returns:      A fresh `EstateHandle` for the hydrated estate.
    /// - Throws:
    ///   - `ReplicationError` if the schema gate fails or a storage operation fails.
    ///   - `GeniusLocusKitError.underlyingEstateFailure` if `Estate.open` fails.
    ///   - `GeniusLocusKitError.invalidManifest` if the manifest is malformed.
    ///   - `GeniusLocusKitError.duplicateEstate` if this estate's UUID is already open.
    func open(
        inMemory: any Storage,
        owner: OwnerCredentials,
        hydrateFrom durable: any Storage,
        now: Date
    ) async throws -> EstateHandle {

        let schema = GeniusLocusKitSchema.estateSchemaDeclaration

        // Step 1 — Open both backends with the composite GLK schema.
        //
        // The replication schema gate (StorageReplicator.replicateFull) checks
        // `currentSchemaVersion(for: schema.kitID)` on BOTH source and destination.
        // A GLK estate in normal operation has its component kit schemas opened
        // individually (LocusKit opens "LocusKit" v1, SynapseKit opens "SynapseKit" v1,
        // etc.), but the GLK composite kitID "GeniusLocusKit" is never registered
        // unless we explicitly open it. We do that here for both backends:
        //
        //   - inMemory:  blank destination — creates all schema-declared tables + registers
        //                "GeniusLocusKit" composite version so the gate sees the composite version on destination.
        //   - durable:   existing source  — CREATE TABLE IF NOT EXISTS is a no-op for
        //                the schema-declared tables; records "GeniusLocusKit" composite version in the migrations
        //                table if not already present. Safe and idempotent.
        try await inMemory.open(schema: schema)
        try await durable.open(schema: schema)

        // Step 2 — Row snapshot + audit event copy.
        // StorageReplicator.hydrate copies all schema-declared tables and the
        // _storagekit_audit table into `inMemory`. After this call the in-memory
        // backend contains the complete ground-truth state from the durable store.
        let cursor = try await StorageReplicator.hydrate(
            into: inMemory,
            from: durable,
            schema: schema
        )
        log.info("hydrate: rows=\(cursor.rowsWritten) auditEvents=\(cursor.auditEventsWritten)")

        // Step 3 — Estate open over the populated in-memory backend.
        // The manifest row is already present (copied in step 2). Estate.open
        // reads it to derive the estate UUID and zoom window.
        //
        // The Keychain key store is passed EXPLICITLY: this is a DURABLE
        // estate being served from hydrated in-memory storage, and its real
        // Ed25519 signing key lives in the login keychain. The backend-keyed
        // default would resolve `.inMemory` → InMemoryEstateIdentityKeyStore
        // and silently fail to load the key (grant signing would throw).
        let handle = try await open(
            storage: inMemory,
            owner: owner,
            identityKeyStore: KeychainEstateIdentityKeyStore()
        )

        // Phases 4-5 and registration — audit replay, matrix tier.
        // Separated into a dedicated method so callers can also call it standalone
        // after a hot-reload (e.g. if they flush-then-hydrate on a live session).
        try await rebuildDerivedAccelerators(for: handle, now: now)

        log.info("open(inMemory:owner:hydrateFrom:now:): estate \(handle.estateUUID, privacy: .public) ready")
        return handle
    }
}
