//! `EstateCoordinator::count_recall_traces`: Return the total number of recall-trace rows in the
//! estate.

use super::*;

impl EstateCoordinator {
    // MARK: - count_recall_traces

    /// Return the total number of recall-trace rows in the estate.
    ///
    /// Used by `moot_estate_status` to report the trace table size.
    pub fn count_recall_traces(
        &self,
        handle: &EstateHandle,
    ) -> Result<usize, VerbDispatchError> {
        let estate = self.estate_for_verb(handle)?;
        estate
            .count_recall_traces()
            .map_err(|e| remap("count_recall_traces", &uuid_to_str(&handle.estate_uuid), e).into())
    }
}
