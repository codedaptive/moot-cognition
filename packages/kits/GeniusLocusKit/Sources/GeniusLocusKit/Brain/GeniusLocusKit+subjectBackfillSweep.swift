
import Foundation
import LocusKit

extension GeniusLocusKit {
    /// Run ONE bounded subject-backfill sweep: enumerate up to
    /// `batchLimit` subject-debt rows (deterministic eventTime-then-id
    /// order), produce + validate + write each, and report. Settled-work
    /// skip is structural — written rows leave the debt predicate, so
    /// reruns never revisit them. Refuses when no producer is
    /// registered: the interactive consent-gated backfill is the only subject
    /// path until one is registered.
    ///
    /// `now` is the caller's clock (determinism I-6): it stamps every
    /// `subject_at` this sweep writes and is checked against the lane's
    /// wait. While a wait recorded by an `.unavailable` answer holds, the
    /// sweep asks the producer nothing and returns a zero report with the
    /// current debt. A sweep past the wait clears it, and records a new one
    /// if the producer answers `.unavailable` again.
    public func subjectBackfillSweep(
        _ handle: EstateHandle,
        batchLimit: Int = 32,
        now: Date
    ) async throws -> SubjectBackfillReport {
        dutyBatchRan(.subjectBackfill, in: handle)
        guard let producer = subjectProducers[handle] else {
            throw GeniusLocusKitError.underlyingEstateFailure(
                reason: "subjectBackfillSweep: no subject producer registered — "
                    + "the rider lane is dark until a model registers (PR-10); "
                    + "use the interactive backfill (missing_subject → setSubject)")
        }
        let estate = try estate(for: handle)
        if let wait = subjectBackfillWaits[handle], wait.holds(at: now) {
            return SubjectBackfillReport(
                written: 0, refused: 0, skippedInadmissible: 0,
                remainingDebt: try await estate.countSubjectDebt(
                    includingPipelines: producer.regeneratesPipelines,
                    refusedBy: producer.pipelineVersion))
        }
        subjectBackfillWaits[handle] = nil
        let batch = try await estate.subjectDebtBatch(
            limit: batchLimit, includingPipelines: producer.regeneratesPipelines,
            refusedBy: producer.pipelineVersion)
        var written = 0
        var refused = 0
        for drawer in batch {
            let candidate: String
            do {
                candidate = Self.subjectCutToContract(
                    try await producer.subject(forContent: drawer.content))
            } catch SubjectProducerError.refused(let reason) {
                // A refusal is a property of this content: mark it for this
                // producer so the row leaves the lane and the next cadence
                // moves on. Any other error propagates and ends the sweep at
                // this drawer, which is not marked; earlier drawers keep their answers.
                _ = try await estate.markSubjectRefused(
                    drawerId: drawer.id, pipelineVersion: producer.pipelineVersion,
                    reason: reason, at: now)
                refused += 1
                continue
            } catch SubjectProducerError.unavailable(let reason) {
                // The service's moment: the lane waits before it asks again.
                subjectBackfillWaits[handle] = SubjectBackfillWait(reason: reason, from: now)
                throw SubjectProducerError.unavailable(reason: reason)
            }
            let violations = SubjectRegister.violations(candidate)
            guard violations.isEmpty else {
                // Inadmissible output is never stored. Left unmarked the row
                // would stay debt and be asked again every sweep, so it is
                // settled as a refusal naming the violations.
                _ = try await estate.markSubjectRefused(
                    drawerId: drawer.id, pipelineVersion: producer.pipelineVersion,
                    reason: Self.subjectInadmissibleReason(violations), at: now)
                refused += 1
                continue
            }
            _ = try await estate.setSubjectRepresentation(
                drawerId: drawer.id,
                subject: candidate,
                pipelineVersion: producer.pipelineVersion,
                at: now)
            written += 1
        }
        let remaining = try await estate.countSubjectDebt(
            includingPipelines: producer.regeneratesPipelines,
            refusedBy: producer.pipelineVersion)
        return SubjectBackfillReport(
            written: written,
            refused: refused,
            skippedInadmissible: 0,
            remainingDebt: remaining)
    }
}
