//! `EstateCoordinator::request_retrain_if_resident`: An import tail's request for the basis
//! retrain: on the resident the retrain-basis duty is queued for the resident's own worker; on a
//! stdio serve nothing is queued and the caller asks through `mootx01 drain` or `moot_reindex`.

use super::*;

impl EstateCoordinator {
    /// An import tail's request for the basis retrain: on the resident the
    /// retrain-basis duty is queued for the resident's own worker; on a stdio
    /// serve nothing is queued and the caller asks through `mootx01 drain` or
    /// `moot_reindex`. Returns whether a duty was queued.
    pub fn request_retrain_if_resident(&self, handle: &EstateHandle, now_millis: i64) -> bool {
        if self.serve_transport(handle) != ServeTransport::Resident {
            return false;
        }
        self.enqueue_duty(handle, crate::brain::duty_queue::DutyKind::RetrainBasis, now_millis).unwrap_or(false)
    }
}
