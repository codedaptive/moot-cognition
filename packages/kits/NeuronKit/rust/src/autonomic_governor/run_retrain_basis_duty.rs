// autonomic_governor/run_retrain_basis_duty.rs
//
// The `run_retrain_basis_duty` function: the claimed RetrainBasis duty lifecycle
// that THETA and ALPHA share. Its result type is `RetrainBasisDutyRun`
// (retrain_basis_duty_run.rs).

use std::sync::{Arc, Mutex};
use genius_locus_kit::brain::duty_queue::DutyKind;
use genius_locus_kit::coordinator::RebuildProgress;
use genius_locus_kit::{EstateCoordinator, EstateHandle};

use super::retrain_basis_duty_run::RetrainBasisDutyRun;

/// Run one basis retrain as a claimed QueueKit job (duty_queue `RetrainBasis`):
/// enqueue and claim under a short coordinator lock, run the retrain outside
/// it, complete under another short lock. A governor that dies mid-retrain
/// leaves a reclaimable job, not a silently skipped day.
///
/// RetrainBasis is not debt-driven, so an accepted enqueue always leaves a job
/// to claim: an empty claim means another live process holds the retrain's
/// claim lease. An enqueue or claim error (a stale handle's `EstateNotOpen`,
/// a failed claim) returns `DutyFailed` with nothing claimed or printed, as
/// Swift's `enqueueDuty` and `drainDuty` throw into the same catch.
///
/// This path does `reindex_corpus`'s bracketing itself, so the coordinator
/// stays free during the retrain. Under the claim lock it calls
/// `basis_retrain_began`, has `retrain` build the retrain body from the
/// coordinator (the body owns what it reads there, such as
/// `retraining_budget`), and opens the rebuild span (moot_rebuild_status).
/// Each progress report the body passes to its callback is recorded under a
/// short lock. Afterwards every claimed job completes, as done when the body
/// returned `Ok`; an `Ok(completed)` is recorded with `record_retrain_outcome`
/// (an error records nothing, as in `reindex_corpus`; a handle no longer
/// open records no outcome and changes no census, and only the entry census
/// cursor is dropped); and
/// `basis_retrain_ended` runs on every exit once the retrain began. If the
/// lock is poisoned after the retrain, only `basis_retrain_ended` runs.
///
/// `label` names the caller in the stderr lines ("REM-THETA", "ALPHA").
pub(crate) fn run_retrain_basis_duty<E, R>(
    coord: &Arc<Mutex<EstateCoordinator>>,
    handle: &EstateHandle,
    now_millis: i64,
    label: &str,
    retrain: impl FnOnce(&EstateCoordinator) -> R,
) -> RetrainBasisDutyRun<E>
where
    R: FnOnce(&dyn Fn(&RebuildProgress)) -> Result<bool, E>,
{
    let (claimed, span, body) = {
        let Ok(guard) = coord.lock() else {
            return RetrainBasisDutyRun::Poisoned;
        };
        let claimed = match guard
            .enqueue_duty(handle, DutyKind::RetrainBasis, now_millis)
            .and_then(|_| guard.claim_duty_jobs(handle, DutyKind::RetrainBasis, now_millis))
        {
            Ok(claimed) => claimed,
            Err(error) => return RetrainBasisDutyRun::DutyFailed(error),
        };
        if claimed.is_empty() {
            eprintln!(
                "AutonomicGovernor: {label} basis-retrain skipped (claim lease held elsewhere); baseline not advanced"
            );
            return RetrainBasisDutyRun::Skipped;
        }
        guard.basis_retrain_began(handle);
        let body = retrain(&guard);
        (claimed, guard.open_derived_rebuild_span(handle), body)
    };
    let outcome = body(&|progress| {
        if let Ok(guard) = coord.lock() {
            guard.record_rebuild_progress(handle, progress.clone());
        }
    });
    let guard = match coord.lock() {
        Ok(guard) => guard,
        Err(poisoned) => {
            poisoned.into_inner().basis_retrain_ended(handle);
            return RetrainBasisDutyRun::Ran(outcome);
        }
    };
    for id in &claimed {
        guard.complete_duty_job(handle, id, outcome.is_ok());
    }
    // The token names this open of the estate: a close (and reopen)
    // during the retrain makes this close a no-op.
    guard.close_derived_rebuild_span(handle, span);
    // On a handle no longer open this records nothing and changes no census;
    // it still drops the entry cursor `basis_retrain_began` kept.
    if let Ok(completed) = outcome {
        guard.record_retrain_outcome(handle, completed);
    }
    guard.basis_retrain_ended(handle);
    RetrainBasisDutyRun::Ran(outcome)
}
