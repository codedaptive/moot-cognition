// The duty producer: `enqueueDuty` queues one job for a duty on an estate,
// single occupancy per estate and duty (DutyKind.swift).

import Foundation
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {

    /// Queue one job for `kind` on this estate. Returns `true` when a job was
    /// sent, `false` when one is already queued (in this process's set, or
    /// debt-driven duties, the estate owes nothing. Throws
    /// `GeniusLocusKitError.counterExhausted` when the HLC generator refuses
    /// the job's stamp: nothing is sent, the generator is unchanged and the
    /// kind is not marked queued. A failed pending count, payload encode or
    /// send throws its queue `DutyBatchStep` failure ("duty <wire name>:
    /// <step>: <error>"), as Rust's `enqueue_duty` does; the census, fact
    /// extraction's work status and the queue's opening throw as they come.
    /// A stale handle (closed, never opened on this kit, or mid-close) throws
    /// `GeniusLocusKitError.estateNotOpen` before any of these. A close, or a
    /// close and reopen, that lands during the census read throws
    /// `estateNotOpen` (`dutyDebt` checks the open before it returns, even
    /// for an estate owing nothing). One that lands during the work-status
    /// read answers `false` when that read finds nothing owed, and otherwise
    /// throws `estateNotOpen` at the queue open (a close) or at the open check
    /// before the send (a close and reopen). One that lands after the census
    /// and before the send throws `estateNotOpen`: the open is checked again
    /// before the pending-job mark, the clock store and the send. A close
    /// during the send itself is not undone: the call returns `true` and the kind is not
    /// marked queued for the closed estate.
    @discardableResult
    func enqueueDuty(_ kind: DutyKind, in handle: EstateHandle, now: Date) async throws -> Bool {
        _ = try estate(for: handle)
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        if dutyQueued[handle]?.contains(kind) == true { return false }
        if kind != .factsBackfill && kind != .retrainBasis {
            guard try await dutyDebt(kind, in: handle, now: now) > 0 else { return false }
        }
        if kind == .factExtraction {
            // Owed work may all be in flight or backing off; the status fold
            // says whether a batch can run now. Read only when debt is owed,
            // so a settled estate never pays the fold.
            guard try await factExtractionWorkStatus(handle, now: now).runnable > 0 else { return false }
        }
        let (queue, hlcValue) = try await ensureDreamingQueue(for: handle)
        // Single occupancy is durable: a job left pending by an earlier
        // process is this process's job, not a reason to queue another.
        if try await DutyBatchStep.pendingCount(kind).run({ try await queue.pendingCount(stream: kind.streamID) }) > 0 {
            // A close during the count cleared this estate's marks; marking
            // now would leave one behind for an estate that is gone.
            guard isStillOpen(handle, since: openGeneration) else {
                throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
            }
            dutyQueued[handle, default: []].insert(kind)
            return false
        }
        var hlc = hlcValue
        let payload = try await DutyBatchStep.payload(kind).run {
            try JSONEncoder().encode(DutyJobPayload(estateUUID: handle.estateUUID, duty: kind))
        }
        // The last await before the clock store and the send is behind us. A
        // close during the awaits above dropped this estate's queue and clock:
        // storing the clock would cache it again past the close, and the send
        // would queue a job for an estate that is gone. A close and reopen
        // gives a new generation, and this queue and clock belong to the
        // earlier open.
        guard isStillOpen(handle, since: openGeneration) else {
            throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID)
        }
        let physMillis = EpochMillis.from(now)
        let stamp = try sendStamp(&hlc, now: physMillis)
        dreamingHLCs[handle] = hlc
        let job = Job(
            id: JobID.generate(),
            streamID: kind.streamID,
            submittedAt: stamp,
            priority: 40,
            payload: payload,
            extensions: ["duty": .string(kind.rawValue)])
        try await DutyBatchStep.send(kind).run { try await queue.send(job) }
        // The send was an await: a close during it cleared the marks.
        if isStillOpen(handle, since: openGeneration) { dutyQueued[handle, default: []].insert(kind) }
        return true
    }
}
