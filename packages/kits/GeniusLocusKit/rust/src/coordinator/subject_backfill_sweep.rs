//! `EstateCoordinator::subject_backfill_sweep`: Run ONE bounded subject-backfill sweep: enumerate
//! up to `batch_limit` subject-debt rows (deterministic eventTime-then-id order), produce +
//! validate + write each, and report.

use super::*;

impl EstateCoordinator {
    /// Run ONE bounded subject-backfill sweep: enumerate up to
    /// `batch_limit` subject-debt rows (deterministic eventTime-then-id
    /// order), produce + validate + write each, and report. Settled-work
    /// skip is structural — written rows leave the debt predicate, so
    /// reruns never revisit them. A handle that is not open is refused
    /// first with `EstateNotOpen`. Refuses while the lane is dark (no
    /// producer): the interactive consent-gated backfill is the only
    /// subject path until a rider exists. During the lane's wait after an
    /// `Unavailable` answer (`now`, epoch millis, before its end) it returns
    /// a zero report with the current debt and asks the producer nothing.
    pub fn subject_backfill_sweep(
        &self,
        handle: &EstateHandle,
        batch_limit: usize,
        now: i64,
    ) -> Result<SubjectBackfillReport, GeniusLocusKitError> {
        let estate = self.estate_for(handle)?;
        self.duty_batch_ran(handle, crate::brain::duty_queue::DutyKind::SubjectBackfill);
        let Some(producer) = self.subject_producers.get(handle) else {
            return Err(GeniusLocusKitError::UnderlyingEstateFailure {
                reason: "subject_backfill_sweep: no subject producer registered — \
                         the rider lane is dark until a model registers; use the \
                         interactive backfill (missing_subject → setSubject)"
                    .to_string(),
            });
        };
        let remaining_debt = || {
            estate
                .count_subject_debt_for_producer(&producer.regenerates_pipelines(), Some(producer.pipeline_version()))
                .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                    reason: format!("count_subject_debt: {e:?}"),
                })
        };
        if SubjectBackfillWait::holds_or_clear(&self.subject_backfill_waits, handle, now) {
            return Ok(SubjectBackfillReport {
                written: 0,
                refused: 0,
                skipped_inadmissible: 0,
                remaining_debt: remaining_debt()?,
            });
        }
        let batch = estate
            .subject_debt_batch_for_producer(
                batch_limit, &producer.regenerates_pipelines(), Some(producer.pipeline_version()))
            .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                reason: format!("subject_debt_batch: {e:?}"),
            })?;
        let mut written = 0usize;
        let mut refused = 0usize;
        for drawer in &batch {
            let candidate = match producer.subject_for_content(&drawer.content) {
                Ok(answer) => subject_cut_to_contract(&answer),
                Err(SubjectProducerError::Refused(reason)) => {
                    // A refusal is a property of this content: mark it for
                    // this producer so the row leaves the lane and the next
                    // cadence moves on. Unavailability records the lane wait
                    // and ends the sweep at this drawer, which is not marked;
                    // earlier drawers keep their answers.
                    estate
                        .mark_subject_refused(&drawer.id, producer.pipeline_version(), &reason, now)
                        .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                            reason: format!("mark_subject_refused: {e:?}"),
                        })?;
                    refused += 1;
                    continue;
                }
                Err(SubjectProducerError::Unavailable(reason)) => {
                    self.subject_backfill_waits
                        .borrow_mut()
                        .insert(*handle, SubjectBackfillWait::after_unavailable(now, &reason));
                    return Err(GeniusLocusKitError::UnderlyingEstateFailure {
                        reason: format!("subject producer: unavailable: {reason}"),
                    });
                }
            };
            let violations = locus_kit::subject_register::violations(&candidate);
            if !violations.is_empty() {
                // Inadmissible output is never stored. It is settled like a
                // refusal, so the row leaves the lane instead of being asked
                // again on every sweep.
                estate
                    .mark_subject_refused(
                        &drawer.id,
                        producer.pipeline_version(),
                        &crate::brain::subject_inadmissible_reason::subject_inadmissible_reason(&violations),
                        now,
                    )
                    .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                        reason: format!("mark_subject_refused: {e:?}"),
                    })?;
                refused += 1;
                continue;
            }
            estate
                .set_subject_representation(
                    &drawer.id,
                    &candidate,
                    producer.pipeline_version(),
                    now,
                )
                .map_err(|e| GeniusLocusKitError::UnderlyingEstateFailure {
                    reason: format!("set_subject_representation: {e:?}"),
                })?;
            written += 1;
        }
        Ok(SubjectBackfillReport {
            written,
            refused,
            skipped_inadmissible: 0,
            remaining_debt: remaining_debt()?,
        })
    }
}
