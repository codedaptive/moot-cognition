//! `EstateCoordinator::append_reindex_complete_marker`: Append a reindex-completion marker — the
//! CYCLE tier-3 boundary.

use super::*;

impl EstateCoordinator {
    /// Append a reindex-completion marker — the CYCLE tier-3 boundary.
    /// `completed_at` is epoch SECONDS at this seam (the tool layer's wall
    /// clock); converted to the HLC boundary's milliseconds here.
    pub fn append_reindex_complete_marker(
        &self,
        handle: &EstateHandle,
        row_count: usize,
        session_id: &str,
        completed_at_secs: i64,
    ) -> Result<(), VerbDispatchError> {
        let estate = self.estate_for_verb(handle)?;
        estate
            .append_reindex_complete_marker(row_count, session_id, completed_at_secs * 1000)
            .map_err(|e| remap("append_reindex_complete_marker", session_id, e).into())
    }
}
