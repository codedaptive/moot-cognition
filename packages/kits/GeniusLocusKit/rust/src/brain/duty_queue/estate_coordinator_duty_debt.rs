// brain/duty_queue/estate_coordinator_duty_debt.rs — the coordinator's duty
// debt read and the census count behind it.

use super::DutyKind;
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    /// How much this estate still owes on `kind`: the incremental census of
    /// `brain/duty_census.rs`, which counts only when something that can
    /// change the answer was written.
    pub fn duty_debt(&self, handle: &EstateHandle, kind: DutyKind) -> Result<usize, GeniusLocusKitError> {
        self.duty_debt_at(handle, kind, substrate_types::epoch_millis::epoch_millis_from_secs(queuekit::wall_now_secs()))
    }

    /// The census itself: count what this estate owes on `kind` now. Every
    /// answer is a query over the estate, so callers go through
    /// `duty_debt_at`, which takes this count only when the estate changed.
    /// Zero when the duty's prerequisite (encoder provisioned, subject
    /// producer, extractor) is absent. The facts backfill has no cheap count
    /// and is paid on demand; the retrain owes 1 while the corpus owes a
    /// basis retrain (`basis_retrain_owed`).
    pub(crate) fn count_duty_debt(&self, handle: &EstateHandle, kind: DutyKind, now: i64) -> Result<usize, GeniusLocusKitError> {
        let estate = self.estate_for(handle)?;
        let count = match kind {
            DutyKind::SpanEncode => {
                let provisioned = matches!(
                    estate.meta(Self::EMBEDDING_PROVIDER_META_KEY),
                    Ok(Some(ref id)) if id == Self::ENCODER_PROVIDER_ID
                );
                if !provisioned || !self.vector_stores.contains_key(handle) {
                    return Ok(0);
                }
                // The duty pays drawers, then facts owed their two vectors,
                // then retired facts still holding vectors (fact_vectors.rs),
                // and one unit when the container centroids are owed a fold.
                let span_debt = estate.count_span_index_debt()
                    .and_then(|drawers| {
                        Ok(drawers
                            + estate.count_fact_vector_debt()?
                            + estate.count_retired_fact_vector_holders()?)
                    })
                    .map_err(|e| Self::duty_failure(kind, format!("debt count: {e:?}")))?;
                let centroid_debt = if self.registered_span_encoder(handle).is_some() {
                    self.container_centroids_owed(handle)
                        .map_err(|e| Self::duty_failure(kind, format!("centroid debt: {e:?}")))?
                } else { false };
                return Ok(span_debt + usize::from(centroid_debt));
            }
            DutyKind::SubjectBackfill => {
                // The sweep's own debt: the producer's regeneration tiers, less
                // the drawers it refused. A count over every NULL subject keeps a
                // refused drawer owed for ever, so the drain stops on it.
                let Some(producer) = self.subject_producers.get(handle) else { return Ok(0) };
                estate.count_subject_debt_for_producer(&producer.regenerates_pipelines(), Some(producer.pipeline_version()))
            }
            DutyKind::FactExtraction => {
                if !self.fact_extractors.contains_key(handle) {
                    return Ok(0);
                }
                // Refused by the build gate: nothing is owed, upgrades included.
                if !self.fact_extraction_permitted(handle)
                    .map_err(|e| Self::duty_failure(kind, format!("fact extraction gate: {e}")))? {
                    return Ok(0);
                }
                let state = self.fact_extraction_work_status(handle, now)?;
                let upgrades = self.provider_upgrade_owed_count(handle, "fact-extraction")
                    .map_err(|e| Self::duty_failure(kind, format!("upgrade debt: {e}")))?;
                return Ok(state.runnable + state.in_flight + state.retrying + state.blocked + upgrades);
            }
            DutyKind::RoomTopics => {
                let rooms = self.room_topics_owed_rooms(handle)
                    .map_err(|e| Self::duty_failure(kind, format!("room topic debt: {e:?}")))?;
                let count = rooms.len();
                self.retain_owed_scopes(handle, kind, rooms);
                return Ok(count);
            }
            DutyKind::LatticeScore => {
                let ordinary = self.lattice_score_owed_count(handle)
                    .map_err(|e| Self::duty_failure(kind, format!("lattice debt: {e}")))?;
                let upgrades = self.provider_upgrade_owed_count(handle, "lattice-score")
                    .map_err(|e| Self::duty_failure(kind, format!("lattice upgrade debt: {e}")))?;
                return Ok(ordinary + upgrades);
            }
            DutyKind::WingLexicon => {
                let wings = self.wing_lexicon_owed_wings(handle, now / 1000)
                    .map_err(|e| Self::duty_failure(kind, format!("wing lexicon debt: {e:?}")))?;
                let count = wings.len();
                self.retain_owed_scopes(handle, kind, wings);
                return Ok(count);
            }
            DutyKind::AnomalySweep => return Ok(self.anomaly_sweep_owed_containers(handle, now)?.len()),
            DutyKind::ChestRebin => return Ok(self.chest_rebin_owed_rooms(handle)?.len()),
            DutyKind::RetrainBasis => return self.basis_retrain_owed(handle)
                .map(usize::from)
                .map_err(|e| Self::duty_failure(kind, format!("retrain debt: {e:?}"))),
            DutyKind::FactsBackfill => return Ok(0),
        };
        count.map_err(|e| Self::duty_failure(kind, format!("debt count: {e:?}")))
    }
}
