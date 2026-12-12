// brain/duty_queue/estate_coordinator_pay_duty_clocked.rs — the coordinator's
// duty settle loop with an optional caller clock, its lease waits and its
// fact-extraction retry wait.

use super::{DutyDrainReport, DutyKind};
use crate::coordinator::{EstateCoordinator, GeniusLocusKitError};
use crate::EstateHandle;

impl EstateCoordinator {
    /// The settle loop: enqueue and drain until the duty owes nothing, or a
    /// batch makes no progress and, for fact extraction, no retry is due
    /// within 120 s; a duty that is not debt-driven stops after any
    /// progress. Returns the units paid in total; `progress` sees
    /// every batch that ran. A stale handle (closed or never opened) fails
    /// with `EstateNotOpen` before the first pass.
    ///
    /// The first pass runs at `now_millis`. With a `clock` (epoch millis),
    /// every later pass reads it at its top, so time a long batch took is
    /// counted; slept waits are not added on top. Without one, the loop's
    /// instant advances by every wait it sleeps and nothing else: the kit
    /// never reads the system clock itself.
    ///
    /// A drain that stood down for a lease held elsewhere is waited out
    /// (`LEASE_WAIT_MILLIS`, at most `MAX_LEASE_WAITS` times) before it counts
    /// as settled. For fact extraction, a pass with no progress while a
    /// source is scheduled for retry waits out that retry (at most
    /// `MAX_RETRY_WAIT_SECS`) instead of settling; a blocked provider is not
    /// waited for.
    pub fn pay_duty_until_settled_clocked(
        &mut self, handle: &EstateHandle, kind: DutyKind, mut now_millis: i64,
        clock: Option<&dyn Fn() -> i64>, mut progress: impl FnMut(&DutyDrainReport),
    ) -> Result<usize, GeniusLocusKitError> {
        self.estate_for(handle)?;
        let mut total = 0usize;
        let mut lease_waits = 0usize;
        let mut first_pass = true;
        loop {
            if let (false, Some(read)) = (first_pass, clock) { now_millis = read(); }
            first_pass = false;
            self.enqueue_duty(handle, kind, now_millis)?;
            let report = self.drain_duty(handle, kind, now_millis)?;
            total += report.units_paid;
            if report.jobs_run > 0 { progress(&report); }
            if report.lease_held && lease_waits < MAX_LEASE_WAITS {
                lease_waits += 1;
                std::thread::sleep(std::time::Duration::from_millis(LEASE_WAIT_MILLIS));
                if clock.is_none() { now_millis = now_millis.saturating_add_unsigned(LEASE_WAIT_MILLIS); }
                continue;
            }
            if report.jobs_run == 0 || !report.made_progress {
                if kind == DutyKind::FactExtraction {
                    if let Some(slept) = self.wait_for_fact_retry(handle, now_millis, clock)? {
                        if clock.is_none() { now_millis = now_millis.saturating_add(slept); }
                        continue;
                    }
                }
                return Ok(total);
            }
            if !kind.debt_driven() || report.remaining_debt == 0 {
                return Ok(total);
            }
        }
    }

    /// The millis slept out to the earliest scheduled fact-extraction retry.
    /// Called only when a pass made no progress, so whatever counts as
    /// runnable could not move; if something is retrying, the pass is a wait,
    /// not settlement. The status is read at the pass instant (it counts a
    /// retry only while its attempt time is still ahead of `pass_now`); the
    /// wait is measured from `clock()` when given, else from `pass_now`.
    /// `None` when nothing is retrying or the wait exceeds
    /// `MAX_RETRY_WAIT_SECS`; `Some(0)` without sleeping when the retry is
    /// already due.
    fn wait_for_fact_retry(
        &self, handle: &EstateHandle, pass_now: i64, clock: Option<&dyn Fn() -> i64>,
    ) -> Result<Option<i64>, GeniusLocusKitError> {
        let status = self.fact_extraction_work_status(handle, pass_now)?;
        let Some(at) = status.next_retry_at.filter(|_| status.retrying > 0) else { return Ok(None) };
        let fresh = clock.map_or(pass_now, |read| read());
        let wait = at - fresh as f64 / 1000.0;
        if wait <= 0.0 { return Ok(Some(0)); }
        if wait > MAX_RETRY_WAIT_SECS { return Ok(None); }
        // One second past the retry instant, so the source is due on the next
        // pass. `wait` is at most MAX_RETRY_WAIT_SECS here, so the slept span
        // is at most 121 000 ms and the cast to i64 cannot overflow.
        let slept = wait + 1.0;
        std::thread::sleep(std::time::Duration::from_secs_f64(slept));
        Ok(Some((slept * 1000.0).ceil() as i64))
    }
}

/// The longest scheduled retry a settle loop sleeps for. A malformed
/// response retries at 30 s; a longer backoff means provider trouble, and the
/// loop settles so the caller can exit instead of hanging.
const MAX_RETRY_WAIT_SECS: f64 = 120.0;
/// How many lease waits a settle loop sleeps for another claimer's lease to
/// clear (a dead holder's lease clears after one).
const MAX_LEASE_WAITS: usize = 4;
/// One lease wait: the drain lease's TTL plus a second, so a dead holder's
/// lease is stale when the loop drains again.
const LEASE_WAIT_MILLIS: u64 = (queuekit::DRAIN_LEASE_TTL_SECS as u64 + 1) * 1000;
