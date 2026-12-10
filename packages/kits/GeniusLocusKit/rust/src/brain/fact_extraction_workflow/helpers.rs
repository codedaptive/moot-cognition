// Helpers the workflow's pieces share: the checkpoint HLC stamp and the
// estate-failure error.

use queuekit::HLC;

use crate::coordinator::GeniusLocusKitError;

pub(super) fn stamp(now: i64) -> HLC {
    HLC {
        physical_time: now,
        logical_count: 0,
        node_id: 0,
    }
}
pub(super) fn failure(error: impl std::fmt::Debug) -> GeniusLocusKitError {
    GeniusLocusKitError::UnderlyingEstateFailure {
        reason: format!("{error:?}"),
    }
}
