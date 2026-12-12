// brain/duty_queue/estate_coordinator_run_duty_batch.rs — the batch body each
// duty runs for a claimed job.

use super::DutyKind;
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    /// The batch body for `kind`, run once as the body of a claimed job inside `drain_duty`'s
    /// deferred checkpoints. Returns the units paid, then the subject backfill's refused and
    /// inadmissible-skipped counts (both 0 for every other duty).
    pub(super) fn run_duty_batch(&mut self, handle: &EstateHandle, kind: DutyKind, now_millis: i64)
        -> Result<(usize, usize, usize), GeniusLocusKitError> {
        let units = match kind {
            DutyKind::SpanEncode => {
                let encoded = self.run_span_encode_batch(handle, now_millis)
                    .map_err(|e| Self::duty_failure(kind, e))?.max(0) as usize;
                // A batch that paid a full encoder batch read full debt pages, so drawers may
                // still be owed and the centroids cannot settle yet; only a short batch takes the
                // count that decides it.
                if encoded >= self.provisioned_encoder_batch(handle) { return Ok((encoded, 0, 0)); }
                let remaining = self.estate_for(handle)?.count_span_index_debt()
                    .map_err(|e| Self::duty_failure(kind, format!("span debt: {e:?}")))?;
                if remaining == 0 && self.settle_container_centroids(handle, now_millis)
                    .map_err(|e| Self::duty_failure(kind, format!("centroid rebuild: {e:?}")))? {
                    Ok(encoded + 1)
                } else { Ok(encoded) }
            }
            DutyKind::SubjectBackfill => {
                if !self.subject_producers.contains_key(handle) {
                    return Ok((0, 0, 0));
                }
                let report = self.subject_backfill_sweep(handle, self.duty_limits(handle).subject_backfill_batch, now_millis)?;
                return Ok((report.written, report.refused, report.skipped_inadmissible));
            }
            DutyKind::FactsBackfill => self
                .backfill_ssc_facts(handle, now_millis)
                .map_err(|e| Self::duty_failure(kind, format!("{e:?}"))),
            DutyKind::FactExtraction => self
                .run_fact_extraction_batch(handle, self.duty_limits(handle).fact_extraction_batch, now_millis)
                .map(|r| r.completed_sources),
            // A refused build is reported but pays nothing: counting it paid
            // kept the settle loop running on the same room forever.
            DutyKind::RoomTopics => self.run_room_topics_batch(handle, 1, now_millis)
                .map(|reports| reports.values().filter(|report| report.completed).count())
                .map_err(|e| Self::duty_failure(kind, format!("room topics: {e:?}"))),
            DutyKind::LatticeScore => {
                let Some(activation) = self.lattice_scorers.get(handle).cloned() else { return Ok((0, 0, 0)); };
                let report = self.run_lattice_score_batch(handle, activation.scorer.as_ref(),
                    &activation.catalog, &activation.policy, 32, now_millis)
                    .map_err(|e| Self::duty_failure(kind, format!("lattice batch: {e}")))?;
                Ok(report.scored + report.negative)
            }
            DutyKind::WingLexicon => self.run_wing_lexicon_batch(handle, now_millis)
                .map_err(|e| Self::duty_failure(kind, format!("wing lexicon: {e:?}"))),
            // A retrain that reached its budget kept the serving basis: it paid
            // nothing, so the debt stays owed.
            DutyKind::RetrainBasis => self
                .reindex_corpus(handle, now_millis)
                .map(usize::from)
                .map_err(|e| Self::duty_failure(kind, format!("{e:?}"))),
            DutyKind::AnomalySweep => {
                self.run_anomaly_sweep_batch(handle, self.duty_limits(handle).anomaly_sweep_chests, now_millis)
            }
            DutyKind::ChestRebin => {
                self.run_chest_rebin_batch(handle, self.duty_limits(handle).chest_rebin_batch, now_millis)
            }
        }?;
        Ok((units, 0, 0))
    }
}
