//! `EstateCoordinator::recall_external`: External-facing recall used by the ARIA boundary: sets
//! `trace_limit` on the frame so the reward cycle records the surfaced rows.

use super::*;

impl EstateCoordinator {
    /// External-facing recall used by the ARIA boundary: sets `trace_limit`
    /// on the frame so the reward cycle records the surfaced rows.
    ///
    /// Only call this from the ARIA_MCP boundary. All internal callers
    /// (dreaming, lenses, recipes, migration) must use `recall` (B-10a).
    ///
    /// Unlike `recall`, this variant does NOT apply the default-50 cap —
    /// external callers receive exactly what `frame.limit` requests (or the
    /// engine's `RECALL_CANDIDATE_CAP` ceiling when no limit is set). The
    /// caller-facing limit is the explicit `frame.limit` from the MCP
    /// request.
    ///
    /// Note: dreaming-item enqueue is NOT performed here. The dreaming enqueue
    /// lives in `recall_scored` (guarded by `request.origin == RecallOrigin::External`)
    /// — the production ARIA boundary uses `recall_scored` for all three external
    /// recall tools (moot_memory_search, moot_recall_precise, moot_recall_shaped).
    /// This method provides the trace-limit wiring for the legacy flat-array
    /// surface; it is not the dreaming enqueue site (recall-driven dreaming, B-10a).
    pub fn recall_external(
        &self,
        handle: &EstateHandle,
        mut frame: RecallFrame,
        now: i64,
    ) -> Result<Vec<Drawer>, VerbDispatchError> {
        let estate = self.estate_for_verb(handle)?;
        // B-10a: only external requests write trace rows.
        frame.trace_limit = Some(frame.limit.unwrap_or(50));
        Ok(estate.recall(frame, now).collect_all())
    }
}
