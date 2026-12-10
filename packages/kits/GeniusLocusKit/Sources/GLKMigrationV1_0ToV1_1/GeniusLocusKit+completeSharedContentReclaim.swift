// GeniusLocusKit+completeSharedContentReclaim.swift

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
    /// Run the physical reclamation and mark the reclaim outcome (the
    /// completion hook). Idempotent: a record not in `reclaimPending`
    /// returns nil without touching storage.
    ///
    /// The reclamation itself is the PersistenceKit maintenance pass (WAL
    /// checkpoint + VACUUM on SQLite) probed via `StorageMaintenance` —
    /// call during a maintenance window; the pass requires quiescence and
    /// enough free disk for the live-page rewrite, and a failure leaves the
    /// record at `reclaimPending` for retry. Backends without a maintenance
    /// surface (or with server-managed reclamation) complete with a nil/no-op
    /// report — the record still flips to `complete`.
    @discardableResult
    func completeSharedContentReclaim(
        handle: EstateHandle, now: Date
    ) async throws -> StorageMaintenanceReport? {
        guard let storage = try? migrationStorage(for: handle) else { return nil }
        let store = SharedContentMigrationStore(storage: storage)
        guard var record = try await store.load(),
              record.state == .reclaimPending else { return nil }
        // Remove the row-level inventories BEFORE physical maintenance. Saving
        // this compact reclaimPending record first makes the freed pages part
        // of the VACUUM itself. Trimming after VACUUM would leave about 60 MB of
        // freelist on the 98k-Drawer qualification estate. A crash here is
        // safe: verification is already complete and the next call retries
        // maintenance from the same reclaimPending state.
        if record.legacyChunkCount == nil {
            record.legacyChunkCount = record.legacyChunkIDs.count
        }
        if record.legacyVectorKeyCount == nil {
            record.legacyVectorKeyCount = record.legacyVectorKeys.count
        }
        record.legacyChunkIDs = []
        record.legacyVectorKeys = []
        record.protectedBaseline = [:]
        try await store.save(record, now: now)
        var report: StorageMaintenanceReport?
        if let maintenance = storage as? any StorageMaintenance {
            // Foreign geometry (file-header byte 20 != 0) makes VACUUM fail with
            // SQLITE_CANTOPEN — "unable to open database: " with an empty filename.
            // The migration lane normalizes at GLKMigrationCatalog.prepare() Step 0,
            // but THIS entry point is reached without prepare(): `mootx01 upgrade`
            // opens the estate and calls straight here, so an estate whose geometry
            // was never normalized still carries reserve != 0 when the VACUUM runs.
            // Normalize here too — it is a cheap no-op once the geometry is correct,
            // and this is the operation that actually requires reserve == 0.
            //
            // A throw leaves the record at reclaimPending exactly as a VACUUM failure
            // does, so the next `mootx01 upgrade` retries from the same state.
            _ = try await maintenance.normalizeGeometry()
            report = try await maintenance.performMaintenance()
        }
        record.reclaimedBytes = report?.reclaimedBytes ?? 0
        record.state = .complete
        try await store.save(record, now: now)
        return report
    }
}
