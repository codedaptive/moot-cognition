// brain/duty_queue/estate_coordinator_drain_duty_body.rs — one duty drain's
// claim, batch, replies and carry-forward.

use super::{DutyDrainReport, DutyKind};
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    pub(super) fn drain_duty_body(&mut self, handle: &EstateHandle, kind: DutyKind, now_millis: i64) -> Result<DutyDrainReport, GeniusLocusKitError> {
        // A recall's cached fetch never outlives this write.
        self.bump_recall_generation(handle);
        let extraction = if kind == DutyKind::FactExtraction {
            self.prepare_fact_extraction_batch(handle, self.duty_limits(handle).fact_extraction_batch, now_millis)?
        } else { None };
        if kind == DutyKind::FactExtraction && extraction.is_none() {
            let remaining_debt = self.duty_debt_at(handle, kind, now_millis)?;
            // With an extractor registered and debt owed, preparation still
            // returns None when the fact-extraction policy gate refuses, no
            // recipe id is registered, the limit is 0, or the drain lease is
            // not acquired; `lease_held` is set for all four.
            let lease_held = self.fact_extractors.contains_key(handle) && remaining_debt > 0;
            return Ok(DutyDrainReport { kind, jobs_run: 0, units_paid: 0,
                refused: 0, skipped_inadmissible: 0, remaining_debt, made_progress: false, lease_held });
        }
        self.ensure_dreaming_queue(handle);
        let batch = {
            let map = self.dreaming_queues.borrow();
            let Some((queue, _)) = map.get(handle) else {
                return Err(Self::duty_failure(kind, "queue entry missing after ensure_dreaming_queue".to_string()));
            };
            queue
                .drain_for_stream(
                    &kind.stream_id(),
                    queuekit::DEFAULT_CLAIM_BATCH_LIMIT,
                    now_millis as f64 / 1000.0,
                )
                .map_err(|e| Self::duty_failure(kind, format!("drain: {e:?}")))?
        };
        if let Some(set) = self.duty_queued.borrow_mut().get_mut(handle) {
            set.remove(&kind);
        }
        // at once (queued by an earlier process) are paid by ONE batch, not one batch each.
        let mut jobs_run = 0usize;
        let mut units_paid = 0usize;
        let mut subject_counts = (0usize, 0usize);
        let mut advanced = false;
        if !batch.is_empty() {
            let result = if kind == DutyKind::FactExtraction {
                extraction.expect("prepared extraction").run()
                    .map(|result| {
                        advanced = result.made_progress;
                        // Published facts are bare kg_facts inserts the audit
                        // log does not carry, each owing its two span vectors:
                        // the span-encode census takes its next count fresh.
                        if result.facts_filed > 0 {
                            self.duty_batch_ran(handle, DutyKind::SpanEncode);
                        }
                        result.completed_sources
                    })
            } else {
                self.run_duty_batch(handle, kind, now_millis).map(|(units, refused, skipped)| {
                    advanced = units > 0;
                    subject_counts = (refused, skipped);
                    units
                })
            };
            match result {
                Ok(paid) => {
                    units_paid = paid;
                    // A batch that paid changed what its own duty owes. The
                    // census recounts a kind only after an audit write or this
                    // mark. The scope-list duties (room topics, wing lexicon)
                    // write CorpusKit tables the audit log does not carry and
                    // settle their own count scope by scope (duty_census.rs),
                    // so they are not marked: a mark would recount every room
                    // or wing after every batch. The anomaly sweep's batch
                    // reports what it scored itself, and a completed retrain
                    // settles its own count. A span-encode batch that paid
                    // a full encoder batch read full debt pages, so debt is
                    // still owed: its count drops by the units paid rather
                    // than being taken again (three counts over the estate per
                    // batch). A short batch is the signal the work is done and
                    // is counted fresh.
                    if advanced && !kind.settles_own_census() {
                        if kind == DutyKind::SpanEncode && paid >= self.provisioned_encoder_batch(handle) {
                            self.duty_batch_paid(handle, kind, paid);
                        } else {
                            self.duty_batch_ran(handle, kind);
                        }
                    }
                    for (job, _session) in &batch {
                        self.reply_duty(handle, &job.id, queuekit::ObservationStatus::Done);
                        jobs_run += 1;
                    }
                }
                Err(error) => {
                    for (job, _session) in &batch {
                        self.reply_duty(handle, &job.id, queuekit::ObservationStatus::DoneWithConcerns);
                    }
                    eprintln!(
                        "mootx01 duty {}: batch failed (estate {:?}): {error:?}",
                        kind.wire_name(),
                        handle.estate_uuid
                    );
                    return Err(error);
                }
            }
        }
        let remaining = self.duty_debt_at(handle, kind, now_millis)?;
        // The span-encode queue is empty: the bulk lanes' own span encoder
        // (held only when `encoder.bulk_compute_unit` differs from
        // `encoder.compute_unit`) is released rather than kept idle.
        if kind == DutyKind::SpanEncode && remaining == 0 {
            self.release_bulk_span_encoder(handle);
        }
        // Carry the work forward: a job that paid something and left debt
        // queues the next batch; a job that paid nothing does not loop. A
        // retrain is one job, never carried forward.
        if jobs_run > 0 && advanced && remaining > 0 && kind != DutyKind::RetrainBasis {
            self.enqueue_duty(handle, kind, now_millis)?;
        }
        Ok(DutyDrainReport { kind, jobs_run, units_paid, refused: subject_counts.0, skipped_inadmissible: subject_counts.1,
            remaining_debt: remaining, made_progress: advanced, lease_held: false })
    }
}
