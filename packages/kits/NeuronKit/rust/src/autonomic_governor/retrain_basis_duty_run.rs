// autonomic_governor/retrain_basis_duty_run.rs
//
// The `RetrainBasisDutyRun` enum: how one `run_retrain_basis_duty` call ended,
// matched by the THETA and ALPHA callers.

use genius_locus_kit::GeniusLocusKitError;

/// How one `run_retrain_basis_duty` call ended.
pub(crate) enum RetrainBasisDutyRun<E> {
    /// The coordinator lock was poisoned: nothing was enqueued or printed.
    Poisoned,
    /// The enqueue or the claim returned an error: nothing was claimed or run,
    /// and nothing was printed.
    DutyFailed(GeniusLocusKitError),
    /// The claim came back empty (another live process holds the claim
    /// lease): the skip line was printed and the retrain did not run.
    Skipped,
    /// The retrain ran under a held claim; its outcome.
    Ran(Result<bool, E>),
}
