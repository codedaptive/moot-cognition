use queuekit::HLC;

use crate::coordinator::GeniusLocusKitError;

pub(super) fn stamp(now: i64) -> HLC {
    sequenced_stamp(now, 0)
}
pub(super) fn sequenced_stamp(now: i64, sequence: i32) -> HLC {
    HLC {
        physical_time: now,
        logical_count: sequence,
        node_id: 0,
    }
}
pub(super) fn failure(error: impl std::fmt::Debug) -> GeniusLocusKitError {
    GeniusLocusKitError::UnderlyingEstateFailure {
        reason: format!("{error:?}"),
    }
}
