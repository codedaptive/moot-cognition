// fact_vectors/storage_failure.rs — wraps a storage or encoder error as an underlying estate failure.

use crate::coordinator::GeniusLocusKitError;
pub(super) fn storage_failure(context: &str, error: impl std::fmt::Debug) -> GeniusLocusKitError {
    GeniusLocusKitError::UnderlyingEstateFailure { reason: format!("{context}: {error:?}") }
}
