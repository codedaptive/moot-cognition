
import Foundation
import PersistenceKit
import PersistenceKitSQLite
import PersistenceKitInMemory
import QueueKit
import SubstrateTypes
import LocusKit

internal extension GeniusLocusKit {
    /// Enqueue a dreaming item for the surfaced drawer set, if the set qualifies.
    ///
    /// Guard (spec §12.2): enqueue only when the deduplicated drawer id set has
    /// ≥ 2 distinct ids (a single drawer makes no pair). Fewer than 2 → no-op.
    ///
    /// On success: one `Job` with `stream_id = "dreaming"` is committed to the
    /// estate's queue.sqlite (or transient backend). One item per recall call.
    ///
    /// On enqueue failure: log via OSLog (error level) and return. A transient
    /// storage error does NOT propagate — recall must never fail because the
    /// dreaming side-effect failed.
    ///
    /// A close, or a close and reopen, while the queue is mounted returns
    /// with nothing stored or sent: the clock and queue belong to the open
    /// that closed.
    ///
    /// `now` is the caller's wall-clock snapshot (Date). No Date() call inside
    /// this engine — determinism rule per GENIUSLOCUSKIT_SPEC I-8.
    ///
    /// - Parameters:
    ///   - drawers: The drawers surfaced by the recall. Order is preserved in the
    ///     payload (result order = deterministic).
    ///   - handle: The estate the recall ran against. Must be open.
    ///   - now: The wall-clock instant at which the recall completed.
    func enqueueDreamingItem(drawers: [Drawer], handle: EstateHandle, now: Date) async {
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        // Deduplicate ids while preserving result order (first occurrence wins).
        // The guard is strictly >1 distinct ids — a set of one makes no pair.
        var seen = Set<String>()
        var distinctIds: [String] = []
        for d in drawers {
            if seen.insert(d.id).inserted {
                distinctIds.append(d.id)
            }
        }
        guard distinctIds.count >= 2 else {
            return
        }

        // Lazy-mount the dreaming queue. Failures here are non-fatal; ensureDreamingQueue
        // already degraded to an in-memory backend on SQLite failure and logged the error.
        // `var` is required: HLCGenerator.send(_:) is a mutating method (it advances the
        // logical clock), so the tuple must be mutable to call it.
        var queueHandle: (queue: QueueKit, hlc: HLCGenerator)
        do {
            queueHandle = try await ensureDreamingQueue(for: handle)
        } catch {
            GLKLog.kit.error(
                "DreamingQueueAPI: ensureDreamingQueue failed (estate \(handle.estateUUID, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
            return
        }

        // Build the payload. recallEventId groups this co-recalled set in the drainer.
        // Uses the same 32-hex JobID shape so the drainer reads a consistent format.
        let item = DreamingItem(
            recallEventId: JobID.generate().rawValue,
            drawerIds: distinctIds
        )
        let payload: Data
        do {
            payload = try JSONEncoder().encode(item)
        } catch {
            // DreamingItem encoding cannot fail (all fields are String / [String]),
            // but surface the error rather than crash if something unexpected happens.
            GLKLog.kit.error(
                "DreamingQueueAPI: DreamingItem encoding failed (estate \(handle.estateUUID, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
            return
        }

        // HLC stamp. Physical time is milliseconds-since-epoch (substrate convention).
        let physMillis = EpochMillis.from(now)
        // A refused stamp is never made up: the job is withheld, as the other
        // failures here are, and the unchanged generator is not written back.
        let stamp: HLC
        do {
            stamp = try sendStamp(&queueHandle.hlc, now: physMillis)
        } catch {
            GLKLog.kit.error(
                "DreamingQueueAPI: HLC stamp refused, dreaming job withheld (estate \(handle.estateUUID, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
            return
        }
        // The mount was an await: after a close the clock would be cached
        // again for an estate that is gone, and the job sent to its queue.
        guard isStillOpen(handle, since: openGeneration) else { return }
        // Write the mutated HLC back to the stored dictionary. HLCGenerator is a
        // value type and send(now:) is mutating: the mutation above advances the
        // LOCAL copy only. Without this write-back, every enqueue call restarts from
        // the same initial HLC state (the logical clock never advances), producing
        // duplicate or out-of-order timestamps in the dreaming queue.
        dreamingHLCs[handle] = queueHandle.hlc

        let job = Job(
            id: JobID.generate(),
            streamID: StreamID(rawValue: "dreaming"),
            submittedAt: stamp,
            priority: 50,
            payload: payload,
            extensions: [:]
        )

        do {
            try await queueHandle.queue.send(job)
        } catch {
            // Enqueue failure is non-fatal — the recall result is already prepared.
            // Log at error level so operators can trace queue.sqlite health issues.
            GLKLog.kit.error(
                "DreamingQueueAPI: dreaming enqueue failed (estate \(handle.estateUUID, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
        }
    }

}
