// intake/rollup_after_reindex.rs — the deferred Merkle full-tree rollup after a
// reindex.
use super::verb_fail::verb_fail;
use crate::coordinator::{EstateCoordinator, VerbDispatchError};
use crate::handle::EstateHandle;

impl EstateCoordinator {
    /// The deferred Merkle full-tree rollup that follows a reindex.
    /// Batch-capture paths (e.g. moot_palace_import) skip per-drawer rollup to
    /// avoid O(N²) work; this O(N) full-tree pass runs once and is idempotent on
    /// an already-current tree. Re-acquire the coord lock briefly for this AFTER
    /// the lock-free enqueue.
    pub fn rollup_after_reindex(
        &mut self,
        handle: &EstateHandle,
        now: i64,
    ) -> Result<(), VerbDispatchError> {
        let estate = self
            .estate_for(handle)
            .map_err(|_| VerbDispatchError::EstateNotOpen { estate_uuid: handle.estate_uuid })?;
        estate
            .rollup_all_merkle_roots(now)
            .map_err(|e| verb_fail(format!("rollup_after_reindex: rollup_all_merkle_roots failed: {e:?}")))?;
        Ok(())
    }
}
