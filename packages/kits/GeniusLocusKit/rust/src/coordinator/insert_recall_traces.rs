//! `EstateCoordinator::insert_recall_traces`: Insert recall-trace rows: the recall path's trace
//! write and maintenance/test seeding for the quiet clock.

use super::*;

impl EstateCoordinator {
    /// Insert recall-trace rows: the recall path's trace write and
    /// maintenance/test seeding for the quiet clock.
    /// `Estate::insert_recall_traces` stores each
    /// `recalled_at` in the millisecond form (LOCUSKIT_SPEC I-7).
    pub fn insert_recall_traces(
        &self,
        handle: &EstateHandle,
        items: &[locus_kit::recall_trace_item::RecallTraceItem],
    ) -> Result<(), VerbDispatchError> {
        let estate = self.estate_for_verb(handle)?;
        estate
            .insert_recall_traces(items)
            .map_err(|e| remap("insert_recall_traces", "", e).into())
    }
}
