// autonomic_governor/theta_retrain_basis_duty.rs
//
// `AutonomicGovernor::theta_retrain_basis_duty`: the THETA-RETRAIN execution,
// one claimed RetrainBasis duty run and its THETA metrics.

use genius_locus_kit::coordinator::RebuildProgress;
use genius_locus_kit::EstateCoordinator;

use super::retrain_basis_duty_run::RetrainBasisDutyRun;
use super::run_retrain_basis_duty::run_retrain_basis_duty;
use super::AutonomicGovernor;

impl AutonomicGovernor {
    /// Run THETA's basis retrain as a claimed RetrainBasis duty and report it.
    ///
    /// `retrain` builds the retrain body over the estate's corpus from the
    /// coordinator under the claim lock (it reads the retraining budget
    /// there), taken as a closure so NeuronKit names no CorpusKit type;
    /// `live_vocab` is the vocabulary baseline decided under the tick's lock
    /// (`None` when the vocabulary read failed).
    ///
    /// An enqueue or claim error (`CounterExhausted` for a refused stamp,
    /// `EstateNotOpen` for a stale handle, or any other duty failure) claims
    /// and runs nothing: THETA reports `theta_retrain_error` and keeps the
    /// baseline, as Swift's throwing `enqueueDuty` and `drainDuty` do. An empty
    /// claim (another live process holds the retrain's claim lease) or a
    /// poisoned coordinator lock skips the retrain: THETA reports it not
    /// completed and keeps the baseline.
    pub(super) fn theta_retrain_basis_duty<E, R>(
        &mut self,
        live_vocab: Option<i64>,
        now_millis: i64,
        now_epoch_secs: f64,
        retrain: impl FnOnce(&EstateCoordinator) -> R,
    ) where
        E: std::fmt::Display,
        R: FnOnce(&dyn Fn(&RebuildProgress)) -> Result<bool, E>,
    {
        match run_retrain_basis_duty(&self.coord, &self.handle, now_millis, "REM-THETA", retrain) {
            RetrainBasisDutyRun::Poisoned => {
                // The helper prints nothing for a poisoned lock; THETA prints
                // its skip line here.
                eprintln!(
                    "AutonomicGovernor: REM-THETA basis-retrain skipped (coordinator lock poisoned); baseline not advanced"
                );
                self.dreaming.report_theta_retrain(false, now_epoch_secs);
            }
            RetrainBasisDutyRun::DutyFailed(error) => {
                eprintln!("AutonomicGovernor: REM-THETA basis-retrain enqueue or claim failed: {error:?}; baseline not advanced");
                self.dreaming.report_dream_error("theta_retrain", &format!("{error:?}"), now_epoch_secs);
            }
            RetrainBasisDutyRun::Skipped => self.dreaming.report_theta_retrain(false, now_epoch_secs),
            // `Ok(false)` is a DEGRADED retrain (a backstop was reached, the
            // serving basis was kept). It must not advance the shared baseline,
            // or the vocabulary drift that hit the backstop is never revisited
            // by a later THETA/ALPHA cycle. GLK records it as not completed, so
            // the resident does not queue it again on this open; its job still
            // completes as done, and the retrain stays owed.
            //
            // Completed, degraded and error outcomes use the same metric names
            // and counts as the dreaming hook seam and Swift THETA.
            RetrainBasisDutyRun::Ran(Err(e)) => self.dreaming.report_dream_error("theta_retrain", &e, now_epoch_secs),
            RetrainBasisDutyRun::Ran(Ok(false)) => {
                eprintln!(
                    "AutonomicGovernor: REM-THETA basis-retrain DEGRADED (backstop reached); baseline not advanced"
                );
                self.dreaming.report_theta_retrain(false, now_epoch_secs);
            }
            RetrainBasisDutyRun::Ran(Ok(true)) => {
                // Advance the shared baseline so ALPHA's delta window starts
                // from this retrain point. Persisted by the tick's save_daemon_state.
                // `None`: the vocabulary read failed, so there is no baseline to move.
                if let Some(live_vocab) = live_vocab {
                    self.dreaming.advance_reindex_vocab(live_vocab);
                }
                self.dreaming.report_theta_retrain(true, now_epoch_secs);
            }
        }
    }
}
