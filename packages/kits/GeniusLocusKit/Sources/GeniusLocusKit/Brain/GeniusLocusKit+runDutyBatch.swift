import Foundation
import CorpusKitProviders
import LocusKit
import MootProductIdentity
import OSLog
import QueueKit
import SubstrateTypes

public extension GeniusLocusKit {
    // Batch sizes per job come from `dutyLimits(for:)` (DutyLimits.swift),
    // host-supplied from the settings module.

    /// The batch body for `kind`, run once as the body of a claimed job inside
    /// `drainDuty`'s deferred checkpoints. Returns the units paid, and for
    /// subjectBackfill the sweep's report (nil for every other duty). A failed
    /// step of spanEncode, factsBackfill, roomTopics, latticeScore, wingLexicon
    /// or retrainBasis throws its `DutyBatchStep` failure (an
    /// `underlyingEstateFailure` naming the duty and the step), as Rust's
    /// `run_duty_batch` does; the other duties' errors, and the short-batch
    /// `estate(for:)` lookup of a stale handle after the span-encode batch,
    /// are thrown as they come. A census count a batch reaches (room topics
    /// and wing lexicon read `dutyOwedScopes`) arrives wrapped as its census
    /// step and is wrapped again by the batch step, as in Rust.
    internal func runDutyBatch(
        _ kind: DutyKind, in handle: EstateHandle, now: Date
    ) async throws -> (units: Int, subject: SubjectBackfillReport?) {
        switch kind {
        case .spanEncode:
            let encoded = try await DutyBatchStep.spanEncodeBatch.run {
                try await runSpanEncodeBatch(handle: handle, now: now)
            }
            // A batch that paid a full encoder batch read full debt pages, so
            // drawers may still be owed and the centroids cannot settle yet;
            // only a short batch takes the count that decides it.
            if encoded < (await provisionedEncoderBatch(for: handle)) {
                let estate = try estate(for: handle)
                if try await DutyBatchStep.spanDebt.run({ try await estate.countSpanIndexDebt() }) == 0,
                   try await DutyBatchStep.centroidRebuild.run({
                       try await settleContainerCentroids(handle, now: now)
                   }) {
                    return (encoded + 1, nil)
                }
            }
            return (encoded, nil)
        case .subjectBackfill:
            guard subjectProducers[handle] != nil else { return (0, nil) }
            let report = try await subjectBackfillSweep(
                handle, batchLimit: dutyLimits(for: handle).subjectBackfillBatch, now: now)
            return (report.written, report)
        case .factsBackfill:
            return (try await DutyBatchStep.factsBackfill.run { try await backfillSSCFacts(handle: handle, now: now) }, nil)
        case .factExtraction:
            return (try await runFactExtractionBatch(
                handle, limit: dutyLimits(for: handle).factExtractionBatch, now: now).completedSources, nil)
        case .roomTopics:
            // A refused build is reported but pays nothing; counting it as paid
            // would keep the settle loop on the same room indefinitely.
            let reports = try await DutyBatchStep.roomTopics.run {
                try await runRoomTopicsBatch(handle, limit: 1, now: now)
            }
            return (reports.values.filter(\.completed).count, nil)
        case .latticeScore:
            guard let activation = latticeScorers[handle] else { return (0, nil) }
            let report = try await DutyBatchStep.latticeBatch.run {
                try await runLatticeScoreBatch(handle, scorer: activation.scorer,
                    catalog: activation.catalog, policy: activation.policy, limit: 32, now: now)
            }
            return (report.scored + report.negative, nil)
        case .wingLexicon:
            return (try await DutyBatchStep.wingLexicon.run { try await runWingLexiconBatch(handle, now: now) }, nil)
        case .retrainBasis:
            // A degraded retrain (a backstop reached) pays nothing: the
            // retrain is still owed.
            return (try await DutyBatchStep.retrainBasis.run { try await reindexCorpus(handle: handle, now: now) } ? 1 : 0, nil)
        case .anomalySweep:
            return (try await runAnomalySweepBatch(handle, limit: dutyLimits(for: handle).anomalySweepChests, now: now), nil)
        case .chestRebin:
            return (try await runChestRebinBatch(handle, limit: dutyLimits(for: handle).chestRebinBatch, now: now), nil)
        }
    }
}
