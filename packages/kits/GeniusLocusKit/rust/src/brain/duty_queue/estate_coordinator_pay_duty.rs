// brain/duty_queue/estate_coordinator_pay_duty.rs — the coordinator's duty
// settle loop and its lease waits.

use super::{DutyDrainReport, DutyKind};
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    /// The settle loop: enqueue and drain until the duty owes nothing or a
    /// batch pays nothing. Returns the units paid in total. A stale handle
    /// (closed or never opened) fails with `EstateNotOpen`.
    pub fn pay_duty_until_settled(&mut self, handle: &EstateHandle, kind: DutyKind, now_millis: i64) -> Result<usize, GeniusLocusKitError> {
        self.pay_duty_until_settled_with(handle, kind, now_millis, |_| {})
    }

    /// The settle loop with a per-batch observer: `progress` sees every batch
    /// that ran, so a finisher can report each one. A drain that stood down
    /// for a lease held elsewhere is waited out (`LEASE_WAIT_MILLIS`, at most
    /// `MAX_LEASE_WAITS` times) before it counts as settled; the loop's clock
    /// advances by every wait it sleeps. A stale handle (closed or never
    /// opened) fails with `EstateNotOpen` before the loop starts.
    pub fn pay_duty_until_settled_with(
        &mut self, handle: &EstateHandle, kind: DutyKind, mut now_millis: i64,
        mut progress: impl FnMut(&DutyDrainReport),
    ) -> Result<usize, GeniusLocusKitError> {
        self.estate_for(handle)?;
        let mut total = 0usize;
        let mut lease_waits = 0usize;
        loop {
            self.enqueue_duty(handle, kind, now_millis)?;
            let report = self.drain_duty(handle, kind, now_millis)?;
            total += report.units_paid;
            if report.jobs_run > 0 { progress(&report); }
            if report.lease_held && lease_waits < MAX_LEASE_WAITS {
                lease_waits += 1;
                std::thread::sleep(std::time::Duration::from_millis(LEASE_WAIT_MILLIS));
                now_millis = now_millis.saturating_add_unsigned(LEASE_WAIT_MILLIS);
                continue;
            }
            if report.jobs_run == 0 || !report.made_progress {
                return Ok(total);
            }
            if !kind.debt_driven() || report.remaining_debt == 0 {
                return Ok(total);
            }
        }
    }
}

/// How many lease waits a settle loop sleeps for another claimer's lease to
/// clear (a dead holder's lease clears after one).
const MAX_LEASE_WAITS: usize = 4;
/// One lease wait: the drain lease's TTL plus a second, so a dead holder's
/// lease is stale when the loop drains again.
const LEASE_WAIT_MILLIS: u64 = (queuekit::DRAIN_LEASE_TTL_SECS as u64 + 1) * 1000;
