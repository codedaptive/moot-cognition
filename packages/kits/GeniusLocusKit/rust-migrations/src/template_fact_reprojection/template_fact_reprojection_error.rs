// Why a template-fact re-projection pass stopped.

/// Why a re-projection pass stopped. Rows rewritten before the failure keep
/// their new values; a rerun continues idempotently.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TemplateFactReprojectionError {
    /// A storage read or write failed; the detail is the storage error.
    Storage(String),
}
