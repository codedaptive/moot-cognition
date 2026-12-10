//! Why a recall time convergence pass stopped.

/// Why a convergence pass stopped. Rows rewritten before the failure keep
/// their new text; a rerun continues idempotently.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RecallTimeConvergenceError {
    /// A storage read or write failed; the detail is the storage error.
    Storage(String),
    /// The storage decoded `recalledAt` as a timestamp: it was opened with the
    /// LocusKit schema, so the pass cannot see the stored text. A caller
    /// error, raised before any row is written, never counted as unreadable.
    SchemaOpenedStorage,
}
