// brain/duty_queue/duty_drain_report.rs — what one `drain_duty` call did.

use super::DutyKind;

/// What one `drain_duty` call did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DutyDrainReport {
    pub kind: DutyKind,
    /// Jobs claimed and completed on the duty's stream.
    pub jobs_run: usize,
    /// Units the batches paid: drawers encoded, subjects written, facts rows
    /// written, sources settled by extraction, or 1 per completed retrain
    /// (0 for a degraded one).
    pub units_paid: usize,
    /// Drawers the drain's batch marked subject-refused, taken from the
    /// subject backfill's `SubjectBackfillReport::refused`; 0 for every
    /// other duty.
    pub refused: usize,
    /// Subject answers the drain's batch skipped unmarked as inadmissible,
    /// taken from `SubjectBackfillReport::skipped_inadmissible`; 0 for every
    /// other duty.
    pub skipped_inadmissible: usize,
    /// Debt still owed after the drain (for the retrain, 1 while the corpus
    /// owes one, else 0).
    pub remaining_debt: usize,
    pub made_progress: bool,
    /// Nothing was claimed because another process holds the duty's claim
    /// lease or, for fact extraction, the stream's drain lease (a dead process
    /// leaves a fresh lease for one TTL). The drainer stood down; a settle
    /// loop waits out the TTL instead of reading this as settled.
    pub lease_held: bool,
}
