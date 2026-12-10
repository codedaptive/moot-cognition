// autonomic_governor/alpha_retrain_basis_duty.rs
//
// The `alpha_retrain_basis_duty` function: builds the ALPHA growth probe's
// `reindex` closure, one claimed RetrainBasis duty run per call.

use std::sync::{Arc, Mutex};
use genius_locus_kit::coordinator::RebuildProgress;
use genius_locus_kit::{EstateCoordinator, EstateHandle};
use crate::dreaming_cycle::DreamingError;

use super::retrain_basis_duty_run::RetrainBasisDutyRun;
use super::run_retrain_basis_duty::run_retrain_basis_duty;

/// The `EstateCorpusGrowthProbe::reindex` closure over `coord`/`handle`.
///
/// `retrain` builds the retrain body over the estate's corpus at a given
/// `now_millis` from the coordinator under the claim lock (it reads the
/// retraining budget there), taken as a closure so NeuronKit names no
/// CorpusKit type.
///
/// The THETA retrain's shape (`run_retrain_basis_duty`): enqueue and claim the
/// RetrainBasis job under a short lock, retrain outside it, complete and
/// record the outcome under another. An enqueue or claim error (including a
/// stale handle's `EstateNotOpen`) is an error (the gate reports
/// `auto_reindex_error`); an empty claim (lease held elsewhere) skips the
/// retrain with `Ok(false)` (the gate reports `auto_reindex_degraded`). Neither
/// advances the baseline, as in Swift's ALPHA probe.
pub(super) fn alpha_retrain_basis_duty<E, R>(
    coord: Arc<Mutex<EstateCoordinator>>,
    handle: EstateHandle,
    retrain: impl Fn(&EstateCoordinator, i64) -> R + Send + Sync + 'static,
) -> Box<dyn Fn(f64) -> Result<bool, DreamingError> + Send + Sync>
where
    E: std::fmt::Display,
    R: FnOnce(&dyn Fn(&RebuildProgress)) -> Result<bool, E>,
{
    Box::new(move |now_secs| {
        let now_millis = substrate_types::epoch_millis::epoch_millis_from_secs(now_secs);
        match run_retrain_basis_duty(&coord, &handle, now_millis, "ALPHA", |guard| retrain(guard, now_millis)) {
            RetrainBasisDutyRun::Poisoned => Err(DreamingError::CoordinatorPoisoned),
            RetrainBasisDutyRun::DutyFailed(error) => Err(DreamingError::OperationFailed(format!("{error:?}"))),
            RetrainBasisDutyRun::Skipped => Ok(false),
            // Incomplete work and errors both retain the vocabulary baseline,
            // but only errors report `auto_reindex_error`.
            RetrainBasisDutyRun::Ran(outcome) => {
                outcome.map_err(|error| DreamingError::OperationFailed(error.to_string()))
            }
        }
    })
}
