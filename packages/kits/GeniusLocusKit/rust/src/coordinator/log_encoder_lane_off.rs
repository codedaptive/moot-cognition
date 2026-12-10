//! `EstateCoordinator::log_encoder_lane_off`: One lane-off line per handle per open: the duty and
//! the fact-vector pass retry activation every cycle while no encoder is registered, and each retry
//! that finds no record lands here.

use super::*;

impl EstateCoordinator {
    /// One lane-off line per handle per open: the duty and the fact-vector
    /// pass retry activation every cycle while no encoder is registered, and
    /// each retry that finds no record lands here. Cleared on close.
    pub(super) fn log_encoder_lane_off(&mut self, handle: &EstateHandle, reason: &str) {
        if !self.encoder_lane_off_logged.insert(*handle) {
            return;
        }
        eprintln!(
            "mootx01 encoder: estate {} lane off, {reason}; no span encoder registered and nothing encoded",
            uuid_to_str(&handle.estate_uuid),
        );
    }
}
