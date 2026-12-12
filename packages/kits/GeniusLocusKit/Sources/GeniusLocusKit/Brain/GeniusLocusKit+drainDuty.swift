import Foundation
import CorpusKitProviders
import LocusKit
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {

    /// Claim the jobs on `kind`'s stream, run ONE batch, reply done to every
    /// claimed job, and re-enqueue while debt remains. Every job on a duty
    /// restarts, which the in-process single-occupancy set cannot see)
    /// are paid by one batch rather than one batch each. A batch error (as
    /// `runDutyBatch` throws it) completes the claimed jobs with concerns and
    /// is rethrown after the reply so the queue never holds a job the process
    /// has given up on. A failed claim (`queue.drain`) throws its
    /// `DutyBatchStep.drain` failure before any job is claimed. A failed done
    /// reply is logged and is not itself a drain failure: the job is counted
    /// as run and the next mount's reclaim resets it (batches are idempotent,
    /// GENIUSLOCUSKIT_SPEC § DUTY_LIFECYCLE).
    ///
    /// The claim, batch and replies are made under the stream's claim lease
    /// (`acquireDutyClaimLease`), released on every exit. While another live
    /// holder has it nothing is claimed, and the report says `leaseHeld`. A
    /// backend with no lease drains without one.
    ///
    /// The whole drain, claim and replies and re-enqueue included, runs with
    /// the estate and queue checkpoints deferred (`withDeferredDutyCheckpoints`):
    /// every connection it writes through holds the same bounded threshold,
    /// so no commit of the drain checkpoints the shared log at SQLite's
    /// default while the batch's own writes have grown it past that. A stale
    /// handle (closed, never opened on this kit, or mid-close) throws
    /// `GeniusLocusKitError.estateNotOpen` before the claim lease is taken.
    /// A close, or a close and reopen, during the drain throws `estateNotOpen`
    /// before its next queued-mark or census write. Before the batch, the
    /// claimed jobs get no reply and are left to the next mount's reclaim. A
    /// throw from inside the batch, or from the census mark after it (a
    /// fact-extraction batch, or a batch that paid a kind that does not
    /// settle its own census), replies to the claimed jobs with concerns, as
    /// a failed batch's are. A throw from the count, or the open check, after
    /// the replies leaves them replied to as done.
    func drainDuty(_ kind: DutyKind, in handle: EstateHandle, now: Date) async throws -> DutyDrainReport {
        _ = try estate(for: handle)
        let claimLease = await acquireDutyClaimLease(kind, in: handle)
        if case .heldByOther = claimLease {
            var report = DutyDrainReport(kind: kind, jobsRun: 0, unitsPaid: 0,
                remainingDebt: try await dutyDebt(kind, in: handle, now: now))
            report.leaseHeld = true
            return report
        }
        defer { if case .held(let lease) = claimLease { lease.release() } }
        return try await withDeferredDutyCheckpoints(handle) { [self] in
            try await drainDutyBody(kind, in: handle, now: now)
        }
    }

    private func drainDutyBody(_ kind: DutyKind, in handle: EstateHandle, now: Date) async throws -> DutyDrainReport {
        let openGeneration = derivedRebuildGenerations[handle] // read before any await
        // A recall's cached fetch never outlives this write: bumped at entry and exit.
        bumpRecallGeneration(handle)
        defer { bumpRecallGeneration(handle) }
        let (queue, _) = try await ensureDreamingQueue(for: handle)
        let extraction = kind == .factExtraction
            ? try await prepareFactExtractionBatch(handle, limit: dutyLimits(for: handle).factExtractionBatch, now: now) : nil
        if kind == .factExtraction && extraction == nil {
            var report = DutyDrainReport(kind: kind, jobsRun: 0, unitsPaid: 0,
                remainingDebt: try await dutyDebt(kind, in: handle, now: now))
            // An extractor is registered and debt is owed, so the only reason
            report.leaseHeld = factExtractors[handle] != nil && report.remainingDebt > 0
            return report
        }
        let batch = try await DutyBatchStep.drain(kind).run {
            try await queue.drain(stream: kind.streamID, limit: QueueClaim.defaultBatchLimit)
        }
        // A close during the awaits above cleared this estate's marks; a close
        // and reopen gives marks that belong to the next open.
        guard isStillOpen(handle, since: openGeneration) else { throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID) }
        dutyQueued[handle]?.remove(kind)
        var jobsRun = 0
        var unitsPaid = 0
        var advanced = false
        var subjectReport: SubjectBackfillReport?
        if !batch.isEmpty {
            do {
                if kind == .factExtraction {
                    let result = try await extraction!.run()
                    unitsPaid = result.completedSources
                    advanced = result.madeProgress
                    guard isStillOpen(handle, since: openGeneration) else { throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID) }
                    // Published facts are bare kg_facts inserts the audit log
                    // does not carry, each owing its two span vectors: the
                    // span-encode census takes its next count fresh.
                    if result.factsFiled > 0 { dutyBatchRan(.spanEncode, in: handle) }
                } else {
                    (unitsPaid, subjectReport) = try await runDutyBatch(kind, in: handle, now: now)
                    advanced = unitsPaid > 0
                    try await markDutyBatchCensus(kind, unitsPaid: unitsPaid, in: handle, since: openGeneration)
                }
            } catch {
                for entry in batch {
                    try? await queue.reply(to: entry.job.id, status: .doneWithConcerns, artifacts: [])
                }
                GLKLog.kit.error(
                    "duty \(kind.rawValue, privacy: .public) batch failed (estate \(handle.estateUUID, privacy: .public)): \(String(describing: error), privacy: .public)")
                throw error
            }
            for entry in batch {
                do {
                    try await queue.reply(to: entry.job.id, status: .done, artifacts: [])
                } catch {
                    GLKLog.kit.error(
                        "duty \(kind.rawValue, privacy: .public) reply failed for \(entry.job.id.rawValue, privacy: .public) (estate \(handle.estateUUID, privacy: .public)): \(String(describing: error), privacy: .public)")
                }
                jobsRun += 1
            }
        }
        let remaining = try await dutyDebt(kind, in: handle, now: now)
        guard isStillOpen(handle, since: openGeneration) else { throw GeniusLocusKitError.estateNotOpen(estateUUID: handle.estateUUID) }
        // The span-encode queue is empty: the bulk lanes' own span encoder
        // (held only when `encoder.bulk_compute_unit` differs from
        // `encoder.compute_unit`) is released rather than kept idle.
        if kind == .spanEncode, remaining == 0 { releaseBulkSpanEncoder(for: handle) }
        // Carry the work forward: a job that paid something and left debt
        // queues the next batch; a job that paid nothing does not loop. One
        // retrain job is one whole retrain, never carried forward.
        if jobsRun > 0, advanced, remaining > 0, kind != .retrainBasis {
            _ = try await enqueueDuty(kind, in: handle, now: now)
        }
        var report = DutyDrainReport(kind: kind, jobsRun: jobsRun, unitsPaid: unitsPaid, remainingDebt: remaining)
        report.madeProgress = advanced
        report.refused = subjectReport?.refused ?? 0
        report.skippedInadmissible = subjectReport?.skippedInadmissible ?? 0
        return report
    }
}
