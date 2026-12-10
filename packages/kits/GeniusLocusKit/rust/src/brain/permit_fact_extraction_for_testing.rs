//! Test seam: switch fact extraction on for one estate. Compiled only under
//! `cfg(test)` or the `test-seams` feature.

use crate::{preferred_worker::FeaturePreference, EstateCoordinator, EstateHandle};

impl EstateCoordinator {
    /// The test-only switch; the shipped build never calls it. Sets the
    /// coordinator's build permit and stores `feature_preference.fact-extraction`
    /// enabled for `handle`, `now_ms` stamping the row.
    pub fn permit_fact_extraction_for_testing(&self, handle: &EstateHandle, now_ms: i64) -> Result<(), String> {
        self.fact_extraction_permit.set(true);
        self.set_feature_preference(handle, &FeaturePreference::enabled("fact-extraction"), now_ms)
    }
}
