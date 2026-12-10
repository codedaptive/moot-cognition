//! Why a canonical payload convergence pass stopped.

/// Why a convergence pass stopped. Rows rewritten before the failure keep
/// their new payload; a rerun continues idempotently.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CanonicalPayloadConvergenceError {
    /// A storage read or write failed; the detail is the storage error.
    Storage(String),
}
