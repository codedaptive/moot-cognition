// brain/duty_queue/estate_coordinator_drain_duty.rs — the coordinator's duty
// drain under the claim lease and deferred checkpoints.

use super::{with_deferred_duty_checkpoints, DutyDrainReport, DutyKind};
use crate::brain::duty_claim_lease::DutyClaimLease;
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    /// Claim the jobs on `kind`'s stream, run one batch for them, reply done,
    /// and re-enqueue while debt remains. A batch error completes the job
    /// with concerns and is returned after the reply so the queue never holds
    /// a job the process has given up on.
    ///
    /// The whole drain, claim and replies and re-enqueue included, runs with the estate and queue
    /// checkpoints deferred (`with_deferred_duty_checkpoints`): every connection it writes through
    /// holds the same bounded threshold, so no commit of the drain checkpoints the shared log at
    /// SQLite's default while the batch's own writes have grown it past that.
    ///
    /// The claim, the batch and the replies run under the duty's claim lease. While another live
    /// process holds it, nothing is claimed and the report says `lease_held`; when no lease can be
    /// taken (no durable checkpoint store) the drain runs without one.
    ///
    /// A stale handle (closed or never opened) fails with `EstateNotOpen`
    /// before any lease or queue is taken.
    pub fn drain_duty(&mut self, handle: &EstateHandle, kind: DutyKind, now_millis: i64) -> Result<DutyDrainReport, GeniusLocusKitError> {
        self.estate_for(handle)?;
        let _lease = match self.take_duty_claim_lease(handle, kind) {
            DutyClaimLease::HeldElsewhere => return Ok(DutyDrainReport { kind, jobs_run: 0, units_paid: 0,
                refused: 0, skipped_inadmissible: 0, remaining_debt: self.duty_debt_at(handle, kind, now_millis)?, made_progress: false, lease_held: true }),
            lease => lease,
        };
        let (estate, queue, wal_pages) = self.duty_checkpoint_targets(handle);
        with_deferred_duty_checkpoints(estate.as_deref(), queue.as_ref(), wal_pages, || self.drain_duty_body(handle, kind, now_millis))
    }
}
